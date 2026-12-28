# Qt patches (Windows build)

ARIS for Windows links a static Qt 6.8.3. One file of it is built from the
copy here instead of Qt's own:

- `qsgthreadedrenderloop.cpp` — Qt Quick's threaded render loop, with three
  fixes taken from Qt 6.10 (each marked `ARIS:`). Without them the interface
  thread could wait for good for the render thread on an expose (the window
  stayed an empty glass pane right after opening): the render thread left a
  sync without waking it when the surface reported no size, and the window it
  renders was set across threads without a lock.

To rebuild it into `libQt6Quick.a` (from the contrib prefix):

```sh
tools/qt-patches/apply.sh <contrib> <qt-host>
```

Qt is LGPL-3.0 / GPL; this file keeps its own license header.
