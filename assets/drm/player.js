// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: the protected player's page. ARIS says what to play (its address,
// its licence server's and the headers it asks for), play, pause, seek, the
// volume, the audio and subtitles; the page says where it is, what it has and
// what went wrong. Shaka Player reads the stream; the keys never leave
// Windows' content protection (Encrypted Media Extensions).
(function () {
    'use strict';

    var video = document.getElementById('v');
    var player = null;
    var serial = 0;
    var announced = false;
    var audioList = [];
    var textList = [];

    function send(m) {
        try {
            window.chrome.webview.postMessage(m);
        } catch (e) { /* not in ARIS */ }
    }
    function log(line) { send({ ev: 'log', line: String(line) }); }
    window.addEventListener('error', function (e) { log('script error: ' + e.message + ' (line ' + e.lineno + ')'); });
    window.addEventListener('unhandledrejection', function (e) {
        var r = e.reason;
        log('unhandled: ' + (r && (r.message || r.code) || r));
    });

    // what a value of an error says, for the log (no bytes, only their size)
    function describe(value) {
        try {
            return JSON.stringify(value, function (key, v) {
                if (v instanceof ArrayBuffer) return '(' + v.byteLength + ' bytes)';
                if (ArrayBuffer.isView(v)) return '(' + v.byteLength + ' bytes)';
                if (v instanceof Error) return v.name + ': ' + v.message;
                if (typeof Event !== 'undefined' && v instanceof Event) return '(event ' + v.type + ')';
                return v;
            }).slice(0, 1500);
        } catch (e) {
            return String(value).slice(0, 1500);
        }
    }

    // ---- what this computer can play ----
    var VIDEO = 'video/mp4; codecs="avc1.640028"';
    var AUDIO = 'audio/mp4; codecs="mp4a.40.2"';
    var PROBES = [
        ['playready', 'com.microsoft.playready.recommendation', '2000', ''],
        ['playready-3000', 'com.microsoft.playready.recommendation', '3000', ''],
        ['playready-legacy', 'com.microsoft.playready', '', ''],
        ['playready-hardware', 'com.microsoft.playready.hardware', '', ''],
        ['widevine', 'com.widevine.alpha', 'SW_SECURE_DECODE', 'SW_SECURE_CRYPTO'],
        ['widevine-hardware', 'com.widevine.alpha', 'HW_SECURE_ALL', 'HW_SECURE_CRYPTO'],
        ['clearkey', 'org.w3.clearkey', '', '']
    ];
    function probe(p) {
        if (!navigator.requestMediaKeySystemAccess)
            return Promise.resolve(false);
        return navigator.requestMediaKeySystemAccess(p[1], [{
            initDataTypes: ['cenc'],
            videoCapabilities: [{ contentType: VIDEO, robustness: p[2] }],
            audioCapabilities: [{ contentType: AUDIO, robustness: p[3] }],
            distinctiveIdentifier: 'optional',
            persistentState: 'optional',
            sessionTypes: ['temporary']
        }]).then(function () { return true; }, function () { return false; });
    }

    // ---- where it is ----
    var lastSent = 0;
    var pendingState = 0;
    function live() { return !!(player && player.isLive && player.isLive()); }
    function state(now) {
        var t = Date.now();
        if (!now && t - lastSent < 250) {
            if (!pendingState)
                pendingState = setTimeout(function () { pendingState = 0; state(true); }, 250 - (t - lastSent));
            return;
        }
        lastSent = t;
        var d = isFinite(video.duration) && !live() ? video.duration : 0;
        send({
            ev: 'state',
            t: video.currentTime || 0,
            d: d,
            paused: video.paused,
            buffering: !!(player && player.isBuffering && player.isBuffering()),
            seekable: d > 0
        });
    }
    ['timeupdate', 'durationchange', 'seeked'].forEach(function (name) {
        video.addEventListener(name, function () { state(false); });
    });
    ['play', 'pause', 'seeking', 'waiting', 'playing'].forEach(function (name) {
        video.addEventListener(name, function () { state(true); });
    });
    video.addEventListener('playing', function () {
        if (announced || !video.videoWidth)
            return;
        announced = true;
        send({ ev: 'playing', width: video.videoWidth, height: video.videoHeight });
    });
    video.addEventListener('ended', function () { state(true); send({ ev: 'ended' }); });

    // ---- what it has: its audio and subtitles ----
    function tracks() {
        if (!player)
            return;
        audioList = player.getAudioTracks ? player.getAudioTracks() : [];
        textList = player.getTextTracks ? player.getTextTracks() : [];
        var shown = player.isTextTrackVisible ? player.isTextTrackVisible() : false;
        send({
            ev: 'tracks',
            audio: audioList.map(function (a, i) {
                return { id: i + 1, language: a.language || '', label: a.label || '', channels: a.channelsCount || 0, selected: !!a.active };
            }),
            text: textList.map(function (s, i) {
                return { id: i + 1, language: s.language || '', label: s.label || '', forced: !!s.forced, selected: shown && !!s.active };
            })
        });
    }

    // ---- what ARIS asks ----
    function configFor(m, legacy) {
        var drm = m.drm || {};
        var widevine = drm.system === 'widevine';
        var headers = drm.headers || {};
        var keys = widevine ? ['com.widevine.alpha']
                            : ['com.microsoft.playready', 'com.microsoft.playready.recommendation'];
        var servers = {}, advanced = {};
        keys.forEach(function (k) {
            servers[k] = drm.licenseUrl;
            advanced[k] = { headers: headers };
        });
        if (!widevine)
            advanced['com.microsoft.playready.recommendation'].videoRobustness = [drm.robustness || '2000'];
        var cfg = {
            drm: {
                servers: servers,
                advanced: advanced,
                // (the manifest's PlayReady, as Windows' current one: unless
                // this computer only has the old one)
                keySystemsMapping: !widevine && !legacy ? { 'com.microsoft.playready': 'com.microsoft.playready.recommendation' } : {},
                preferredKeySystems: widevine ? ['com.widevine.alpha'] : (legacy ? ['com.microsoft.playready'] : ['com.microsoft.playready.recommendation'])
            },
            streaming: { bufferingGoal: 30, rebufferingGoal: 2 }
        };
        var languages = (m.audioLanguages || []).filter(function (l) { return typeof l === 'string' && l; });
        if (languages.length)
            cfg.preferredAudio = languages.map(function (l) { return { language: l }; });
        return cfg;
    }

    function hook(p, mine) {
        p.addEventListener('error', function (e) {
            if (mine === serial)
                failed(e.detail);
        });
        p.addEventListener('buffering', function () { if (mine === serial) state(true); });
        ['trackschanged', 'variantchanged', 'textchanged', 'texttrackvisibility', 'adaptation'].forEach(function (name) {
            p.addEventListener(name, function () { if (mine === serial) tracks(); });
        });
        var net = p.getNetworkingEngine();
        var LICENSE = shaka.net.NetworkingEngine.RequestType.LICENSE;
        net.registerRequestFilter(function (type, request) {
            if (type === LICENSE)
                log('licence asked of ' + String(request.uris[0]).split('?')[0] + ' (' + (request.body ? request.body.byteLength : 0) + ' bytes)');
        });
        net.registerResponseFilter(function (type, response) {
            if (type === LICENSE)
                log('licence answered ' + (response.status || '') + ' (' + (response.data ? response.data.byteLength : 0) + ' bytes)');
        });
    }

    function failed(error) {
        var e = error || {};
        send({
            ev: 'error',
            code: e.code || 0,
            category: e.category || 0,
            severity: e.severity || 0,
            message: e.message || String(error),
            data: describe(e.data)
        });
    }

    function attempt(m, legacy) {
        var mine = ++serial;
        announced = false;
        var p = new shaka.Player();
        player = p;
        hook(p, mine);
        return p.attach(video).then(function () {
            p.configure(configFor(m, legacy));
            video.volume = Math.max(0, Math.min(1, m.volume === undefined ? 1 : m.volume));
            video.muted = !!m.muted;
            return p.load(m.url, m.start > 0 ? m.start : null);
        }).then(function () {
            if (mine !== serial)
                return;
            var kind = p.keySystem ? p.keySystem() : '';
            var variant = (p.getVariantTracks ? p.getVariantTracks() : []).filter(function (v) { return v.active; })[0];
            log('loaded with ' + (kind || 'no key system') + (variant ? ', ' + variant.width + 'x' + variant.height + ' ' + variant.videoCodec + ' / ' + variant.audioCodec : '')
                + (p.isLive() ? ', live' : ''));
            tracks();
            state(true);
            return video.play().catch(function (e) {
                log('did not start by itself: ' + (e && e.name));
                state(true);
            });
        }, function (e) {
            if (mine !== serial)
                return;
            var drm = m.drm || {};
            // 6001: no such protection here; the old PlayReady, else nothing
            if (e && e.code === 6001 && !legacy && drm.system !== 'widevine') {
                log('Windows’ current PlayReady refused; trying the old one');
                return p.destroy().then(function () { return attempt(m, true); });
            }
            failed(e);
        });
    }

    var commands = {
        load: function (m) {
            if (!m.url || !m.drm || !m.drm.licenseUrl) {
                failed({ code: 0, message: 'nothing to play' });
                return;
            }
            log('loading ' + String(m.url).split('?')[0] + ' (' + (m.drm.system || 'playready') + ')');
            attempt(m, false);
        },
        pause: function (m) {
            if (m.value)
                video.pause();
            else
                video.play().catch(function (e) { log('play: ' + (e && e.name)); });
        },
        seek: function (m) {
            if (isFinite(m.t))
                video.currentTime = Math.max(0, m.t);
        },
        volume: function (m) {
            video.volume = Math.max(0, Math.min(1, +m.v || 0));
            video.muted = !!m.muted;
        },
        audio: function (m) {
            var a = audioList[(m.id | 0) - 1];
            if (!player || !a)
                return;
            if (player.selectAudioTrack)
                player.selectAudioTrack(a);
            else
                player.selectAudioLanguage(a.language, (a.roles || [])[0]);
            tracks();
        },
        text: function (m) {
            if (!player)
                return;
            var s = textList[(m.id | 0) - 1];
            if (s) {
                player.selectTextTrack(s);
                player.setTextTrackVisibility(true);
            } else {
                player.setTextTrackVisibility(false);
            }
            tracks();
        }
    };
    window.chrome.webview.addEventListener('message', function (e) {
        var m = e.data;
        if (m && typeof m === 'object' && Object.prototype.hasOwnProperty.call(commands, m.cmd))
            commands[m.cmd](m);
    });

    // ---- ready: what it is, and what it can play here ----
    shaka.polyfill.installAll();
    Promise.all(PROBES.map(probe)).then(function (results) {
        var systems = {};
        PROBES.forEach(function (p, i) { systems[p[0]] = results[i]; });
        send({
            ev: 'ready',
            version: 'Shaka Player ' + shaka.Player.version,
            supported: shaka.Player.isBrowserSupported(),
            keySystems: systems,
            agent: navigator.userAgent
        });
    });
})();
