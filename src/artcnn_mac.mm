// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "artcnn_mac.h"

#include <QFile>
#include <QtGlobal>

#include <algorithm>
#include <cstring>
#include <mutex>
#include <vector>

#import <MetalPerformanceShaders/MetalPerformanceShaders.h>

// one convolution's weights, as Metal Performance Shaders asks for them
@interface ArisConvWeights : NSObject <MPSCNNConvolutionDataSource>
- (instancetype)initWithWeights:(NSData *)weights
                           bias:(NSData *)bias
                         inputs:(NSUInteger)inputs
                        outputs:(NSUInteger)outputs
                           relu:(BOOL)relu
                          label:(NSString *)label;
@end

@implementation ArisConvWeights {
    NSData *_weights;
    NSData *_bias;
    NSUInteger _inputs;
    NSUInteger _outputs;
    BOOL _relu;
    NSString *_label;
}

- (instancetype)initWithWeights:(NSData *)weights
                           bias:(NSData *)bias
                         inputs:(NSUInteger)inputs
                        outputs:(NSUInteger)outputs
                           relu:(BOOL)relu
                          label:(NSString *)label
{
    if ((self = [super init])) {
        _weights = weights;
        _bias = bias;
        _inputs = inputs;
        _outputs = outputs;
        _relu = relu;
        _label = label;
    }
    return self;
}

- (MPSDataType)dataType { return MPSDataTypeFloat32; }

- (MPSCNNConvolutionDescriptor *)descriptor
{
    MPSCNNConvolutionDescriptor *d = [MPSCNNConvolutionDescriptor cnnConvolutionDescriptorWithKernelWidth:3
                                                                                              kernelHeight:3
                                                                                      inputFeatureChannels:_inputs
                                                                                     outputFeatureChannels:_outputs];
    if (_relu)
        d.fusedNeuronDescriptor = [MPSNNNeuronDescriptor cnnNeuronDescriptorWithType:MPSCNNNeuronTypeReLU];
    return d;
}

- (void *)weights { return const_cast<void *>(_weights.bytes); }
- (float *)biasTerms { return static_cast<float *>(const_cast<void *>(_bias.bytes)); }
- (BOOL)load { return YES; }
- (void)purge {}
- (NSString *)label { return _label; }
- (id)copyWithZone:(NSZone *)zone { return self; }
@end

// the luma (BT.709, of the encoded values, as the network learnt it) in; the
// network's four channels out as each 2×2's pixels, the luma they give put
// in the picture scaled smoothly (its colour kept: in Y'CbCr only Y' changes)
static const char *const kShaders = R"(
#include <metal_stdlib>
using namespace metal;

constant half3 kLuma = half3(0.2126h, 0.7152h, 0.0722h);

kernel void artcnn_luma(texture2d<half, access::read> src [[texture(0)]],
                        texture2d<half, access::write> luma [[texture(1)]],
                        uint2 gid [[thread_position_in_grid]])
{
    if (gid.x >= luma.get_width() || gid.y >= luma.get_height())
        return;
    const half3 rgb = src.read(gid).rgb;
    luma.write(half4(dot(rgb, kLuma), 0.0h, 0.0h, 0.0h), gid);
}

kernel void artcnn_out(texture2d<half, access::read> net [[texture(0)]],
                       texture2d<half, access::sample> src [[texture(1)]],
                       texture2d<half, access::write> dst [[texture(2)]],
                       uint2 gid [[thread_position_in_grid]])
{
    if (gid.x >= dst.get_width() || gid.y >= dst.get_height())
        return;
    constexpr sampler smooth(coord::normalized, address::clamp_to_edge, filter::linear);
    const float2 uv = (float2(gid) + 0.5) / float2(dst.get_width(), dst.get_height());
    const half3 up = src.sample(smooth, uv).rgb;
    const half4 four = net.read(gid / 2);
    const uint which = (gid.y & 1) * 2 + (gid.x & 1);
    const half y = clamp(four[which], 0.0h, 1.0h);
    const half3 rgb = clamp(up + (y - dot(up, kLuma)), 0.0h, 1.0h);
    dst.write(half4(rgb, 1.0h), gid);
}
)";

struct ArtCnn::Impl
{
    id<MTLDevice> device = nil;
    id<MTLComputePipelineState> luma = nil;
    id<MTLComputePipelineState> out = nil;
    std::vector<MPSCNNConvolution *> convs;
    MPSCNNAdd *add = nil;
    // the pictures between the layers, for one size
    NSUInteger width = 0, height = 0;
    MPSImage *in = nil, *first = nil, *a = nil, *b = nil, *net = nil;
    std::mutex lock;

    MPSImage *image(NSUInteger w, NSUInteger h, NSUInteger channels)
    {
        MPSImageDescriptor *d = [MPSImageDescriptor imageDescriptorWithChannelFormat:MPSImageFeatureChannelFormatFloat16
                                                                               width:w
                                                                              height:h
                                                                     featureChannels:channels];
        d.storageMode = MTLStorageModePrivate;
        d.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
        return [[MPSImage alloc] initWithDevice:device imageDescriptor:d];
    }

    bool sized(NSUInteger w, NSUInteger h)
    {
        if (w == width && h == height && in)
            return true;
        width = w;
        height = h;
        in = image(w, h, 1);
        first = image(w, h, 16);
        a = image(w, h, 16);
        b = image(w, h, 16);
        net = image(w, h, 4);
        return in && first && a && b && net;
    }

    static void dispatch(id<MTLComputeCommandEncoder> enc, id<MTLComputePipelineState> p, NSUInteger w, NSUInteger h)
    {
        const NSUInteger tw = p.threadExecutionWidth;
        const NSUInteger th = std::max<NSUInteger>(1, p.maxTotalThreadsPerThreadgroup / tw);
        [enc setComputePipelineState:p];
        [enc dispatchThreads:MTLSizeMake(w, h, 1) threadsPerThreadgroup:MTLSizeMake(tw, th, 1)];
    }
};

std::unique_ptr<ArtCnn> ArtCnn::create(id<MTLDevice> device)
{
    if (!device || !MPSSupportsMTLDevice(device))
        return nullptr;
    QFile file(QStringLiteral(":/artcnn/ArtCNN_C4F16.bin"));
    if (!file.open(QIODevice::ReadOnly))
        return nullptr;
    const QByteArray data = file.readAll();
    if (data.size() < 8 || !data.startsWith("ACNN"))
        return nullptr;

    std::unique_ptr<ArtCnn> self(new ArtCnn);
    self->d = std::make_unique<Impl>();
    Impl &d = *self->d;
    d.device = device;

    // the layers: 1→16; 16→16 ×4 with ReLU; 16→16; 16→4
    const char *at = data.constData() + 4;
    const char *end = data.constData() + data.size();
    quint32 count = 0;
    memcpy(&count, at, 4);
    at += 4;
    if (count != 7)
        return nullptr;
    for (quint32 i = 0; i < count; ++i) {
        quint32 outputs = 0, inputs = 0;
        if (end - at < 8)
            return nullptr;
        memcpy(&outputs, at, 4);
        memcpy(&inputs, at + 4, 4);
        at += 8;
        const qsizetype weightBytes = qsizetype(outputs) * 9 * inputs * 4;
        const qsizetype biasBytes = qsizetype(outputs) * 4;
        if (end - at < weightBytes + biasBytes)
            return nullptr;
        NSData *weights = [NSData dataWithBytes:at length:NSUInteger(weightBytes)];
        NSData *bias = [NSData dataWithBytes:at + weightBytes length:NSUInteger(biasBytes)];
        at += weightBytes + biasBytes;
        ArisConvWeights *source = [[ArisConvWeights alloc] initWithWeights:weights
                                                                      bias:bias
                                                                    inputs:inputs
                                                                   outputs:outputs
                                                                      relu:(i >= 1 && i <= 4)
                                                                     label:[NSString stringWithFormat:@"ArtCNN conv %u", i]];
        MPSCNNConvolution *conv = [[MPSCNNConvolution alloc] initWithDevice:device weights:source];
        if (!conv)
            return nullptr;
        // (outside the picture: its edge, as mpv's shader reads it)
        conv.edgeMode = MPSImageEdgeModeClamp;
        d.convs.push_back(conv);
    }
    d.add = [[MPSCNNAdd alloc] initWithDevice:device];

    NSError *error = nil;
    id<MTLLibrary> library = [device newLibraryWithSource:[NSString stringWithUTF8String:kShaders] options:nil error:&error];
    if (!library) {
        qWarning("video: ArtCNN's shaders: %s", error.localizedDescription.UTF8String);
        return nullptr;
    }
    d.luma = [device newComputePipelineStateWithFunction:[library newFunctionWithName:@"artcnn_luma"] error:&error];
    d.out = [device newComputePipelineStateWithFunction:[library newFunctionWithName:@"artcnn_out"] error:&error];
    if (!d.luma || !d.out || !d.add)
        return nullptr;
    return self;
}

ArtCnn::~ArtCnn() = default;

bool ArtCnn::encode(id<MTLCommandBuffer> cb, id<MTLTexture> src, id<MTLTexture> dst)
{
    if (!cb || !src || !dst)
        return false;
    std::lock_guard<std::mutex> guard(d->lock);
    const NSUInteger w = src.width, h = src.height;
    if (dst.width != w * 2 || dst.height != h * 2 || !d->sized(w, h))
        return false;

    id<MTLComputeCommandEncoder> enc = [cb computeCommandEncoder];
    [enc setTexture:src atIndex:0];
    [enc setTexture:d->in.texture atIndex:1];
    Impl::dispatch(enc, d->luma, w, h);
    [enc endEncoding];

    [d->convs[0] encodeToCommandBuffer:cb sourceImage:d->in destinationImage:d->first];
    [d->convs[1] encodeToCommandBuffer:cb sourceImage:d->first destinationImage:d->a];
    [d->convs[2] encodeToCommandBuffer:cb sourceImage:d->a destinationImage:d->b];
    [d->convs[3] encodeToCommandBuffer:cb sourceImage:d->b destinationImage:d->a];
    [d->convs[4] encodeToCommandBuffer:cb sourceImage:d->a destinationImage:d->b];
    [d->convs[5] encodeToCommandBuffer:cb sourceImage:d->b destinationImage:d->a];
    [d->add encodeToCommandBuffer:cb primaryImage:d->a secondaryImage:d->first destinationImage:d->b];
    [d->convs[6] encodeToCommandBuffer:cb sourceImage:d->b destinationImage:d->net];

    enc = [cb computeCommandEncoder];
    [enc setTexture:d->net.texture atIndex:0];
    [enc setTexture:src atIndex:1];
    [enc setTexture:dst atIndex:2];
    Impl::dispatch(enc, d->out, w * 2, h * 2);
    [enc endEncoding];
    return true;
}
