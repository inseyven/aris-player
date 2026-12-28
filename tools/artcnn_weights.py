# Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
# ArtCNN C4F16's weights for ARIS on a Mac (Metal Performance Shaders), from
# the model's ONNX (https://github.com/Artoriuz/ArtCNN, MIT): the same network
# as ArtCNN_C4F16.glsl, which mpv runs on Windows and Linux.
#   python3 tools/artcnn_weights.py ArtCNN_C4F16.onnx assets/artcnn/ArtCNN_C4F16.bin
# The file: "ACNN", the layers' count, then each layer: outputs, inputs (u32),
# its 3×3 weights as MPS takes them (output, row, column, input) and its biases,
# little-endian float32. The network: conv 1→16; four conv 16→16 with ReLU;
# conv 16→16, added to the first one's output; conv 16→4; the four channels
# the four pixels of each 2×2 (depth to space), clipped to 0..1.
import struct, sys
import numpy as np
import onnx
from onnx import numpy_helper

model = onnx.load(sys.argv[1])
weights = {t.name: numpy_helper.to_array(t) for t in model.graph.initializer}
convs = [n for n in model.graph.node if n.op_type == 'Conv']
with open(sys.argv[2], 'wb') as f:
    f.write(b'ACNN')
    f.write(struct.pack('<I', len(convs)))
    for c in convs:
        w = weights[c.input[1]].astype(np.float32)
        b = weights[c.input[2]].astype(np.float32)
        f.write(struct.pack('<II', w.shape[0], w.shape[1]))
        f.write(np.ascontiguousarray(w.transpose(0, 2, 3, 1)).astype('<f4').tobytes())
        f.write(b.astype('<f4').tobytes())
