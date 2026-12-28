// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "mpvvideoitem.h"

// (macOS: mpvvideoitem_mac.mm)
#ifndef Q_OS_MACOS
#include "mpvplayer.h"

#include <QOpenGLContext>
#include <QOpenGLFramebufferObject>
#include <QQuickWindow>

#include <mpv/render_gl.h>

static MpvPlayer *s_player = nullptr;

void MpvVideoItem::setPlayer(MpvPlayer *player) { s_player = player; }
MpvPlayer *MpvVideoItem::player() { return s_player; }

static void *getProcAddress(void *, const char *name)
{
    QOpenGLContext *ctx = QOpenGLContext::currentContext();
    return ctx ? reinterpret_cast<void *>(ctx->getProcAddress(QByteArray(name))) : nullptr;
}

class MpvRenderer : public QQuickFramebufferObject::Renderer
{
public:
    explicit MpvRenderer(const MpvVideoItem *item)
        : m_item(item)
    {}

    ~MpvRenderer() override
    {
        if (m_ctx)
            mpv_render_context_free(m_ctx);
    }

    QOpenGLFramebufferObject *createFramebufferObject(const QSize &size) override
    {
        if (!m_ctx && s_player && s_player->handle()) {
            mpv_opengl_init_params glParams{getProcAddress, nullptr};
            mpv_render_param params[] = {
                {MPV_RENDER_PARAM_API_TYPE, const_cast<char *>(MPV_RENDER_API_TYPE_OPENGL)},
                {MPV_RENDER_PARAM_OPENGL_INIT_PARAMS, &glParams},
                {MPV_RENDER_PARAM_INVALID, nullptr},
            };
            if (mpv_render_context_create(&m_ctx, s_player->handle(), params) < 0)
                qWarning("could not create the mpv render context");
            else {
                mpv_render_context_set_update_callback(m_ctx, [](void *ctx) {
                    QMetaObject::invokeMethod(static_cast<MpvVideoItem *>(ctx), "update", Qt::QueuedConnection);
                }, const_cast<MpvVideoItem *>(m_item));
                QMetaObject::invokeMethod(s_player, &MpvPlayer::setRenderReady, Qt::QueuedConnection);
            }
        }
        return QQuickFramebufferObject::Renderer::createFramebufferObject(size);
    }

    void render() override
    {
        if (!m_ctx)
            return;
        QOpenGLFramebufferObject *fbo = framebufferObject();
        mpv_opengl_fbo mpfbo{int(fbo->handle()), fbo->width(), fbo->height(), 0};
        int flipY = 0;
        mpv_render_param params[] = {
            {MPV_RENDER_PARAM_OPENGL_FBO, &mpfbo},
            {MPV_RENDER_PARAM_FLIP_Y, &flipY},
            {MPV_RENDER_PARAM_INVALID, nullptr},
        };
        mpv_render_context_render(m_ctx, params);
    }

private:
    const MpvVideoItem *m_item;
    mpv_render_context *m_ctx = nullptr;
};

MpvVideoItem::MpvVideoItem(QQuickItem *parent)
    : QQuickFramebufferObject(parent)
{
    setMirrorVertically(true);
}

MpvVideoItem::~MpvVideoItem() = default;

QQuickFramebufferObject::Renderer *MpvVideoItem::createRenderer() const
{
    return new MpvRenderer(this);
}
#endif
