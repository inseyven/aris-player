// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - mpv video rendered inside the Qt Quick scene (Linux, macOS)
#pragma once

#include <QtGlobal>
#ifdef Q_OS_MACOS
#include <QQuickItem>
#include <QTimer>
#else
#include <QQuickFramebufferObject>
#endif

struct mpv_handle;
struct mpv_render_context;
class MpvPlayer;

#ifdef Q_OS_MACOS
class MacVideo;

// macOS: the interface draws with Metal. mpv renders (libmpv OpenGL render
// API, in a context of its own) into IOSurfaces Metal reads without a copy;
// MetalFX upscales them to the size shown when Super Resolution is on.
class MpvVideoItem : public QQuickItem
{
    Q_OBJECT
    // HDR on a screen with EDR: the picture is in a layer of its own below
    // the scene (which is see-through over it then), not in the scene
    Q_PROPERTY(bool nativeLayer READ nativeLayer NOTIFY nativeLayerChanged FINAL)

public:
    explicit MpvVideoItem(QQuickItem *parent = nullptr);
    ~MpvVideoItem() override;

    static void setPlayer(MpvPlayer *player);
    static MpvPlayer *player();

    bool nativeLayer() const { return m_hdrView || m_drmView; }

signals:
    void frameReady();
    void nativeLayerChanged();

protected:
    QSGNode *updatePaintNode(QSGNode *node, UpdatePaintNodeData *) override;
    void releaseResources() override;
    void geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) override;
    void itemChange(ItemChange change, const ItemChangeData &value) override;

private:
    void attach(QQuickWindow *window);
    void renderFrame();
    void invalidate();
    void updateHdr();

    MacVideo *m_video = nullptr; // render thread
    QQuickWindow *m_window = nullptr;
    void *m_hdrView = nullptr;   // NSView (retained) with the EDR CAMetalLayer
    void *m_drmView = nullptr;   // NSView (retained) with protected video's layer
    void updateProtected();
    double m_headroom = 0;       // what mpv was told (0: SDR)
    bool m_discontinuity = false;
    // what is shown of Apple's effects' pictures (MacVideo::setDisplay)
    int m_dispSlot = -1;
    int m_dispPhase = 1;
    void showProcessed(int slot, bool between, qint64 at);
    QTimer *m_hdrTimer = nullptr;
};
#else
// On Windows mpv renders into its own native D3D11 window (HDR, RTX video
// processing). On Linux it renders through the libmpv OpenGL render API into
// this item, so the controls are ordinary items above it.
class MpvVideoItem : public QQuickFramebufferObject
{
    Q_OBJECT

public:
    explicit MpvVideoItem(QQuickItem *parent = nullptr);
    ~MpvVideoItem() override;

    Renderer *createRenderer() const override;

    static void setPlayer(MpvPlayer *player);
    static MpvPlayer *player();

signals:
    void frameReady();

private:
    friend class MpvRenderer;
};
#endif
