# media_kit_video, as Starumi uses it

The part of [media_kit](https://github.com/media-kit/media-kit) that shows the video, from [Predidit's version](https://github.com/Predidit/media-kit) at `cb24ad3ba9b3095ff1f6737d756a5f67cdb0796b`. It is under the MIT licence (`LICENSE`).

It is kept here because of these changes, in how each picture gets to the screen. On iOS:

- `SwappableObjectManager.swift`: mpv never draws into a buffer that may still be on the screen, and the last picture stays when the size changes. Both used to show as a black flash.
- `TextureHW.swift`: a picture is only handed on once the graphics chip has finished it. There is a fourth buffer.
- `TextureSW.swift`: the same for the simulator.
- `VideoOutput.swift`: several redraws that wait for the main thread become one.
- `PictureInPicture.swift` is Starumi's own: it hands each picture to AVKit as well. `VideoOutput.useGraphics` changes to drawing on the processor while the app is in the background, where iOS doesn't let it use the graphics chip.

The code for iOS and Windows is here. Two things are changed on Windows, for the same reason:

- `mailbox_swap_chain.cc`: a finished frame is shown at once. It used to wait for the one after it, so a paused video that was drawn anew stayed black.
- `video_output.cc`: a picture of another size is only shown once there is a frame on it, and the one before keeps its last frame until then. A frame that takes longer than the wait is shown as soon as it is done, also when the video is paused.

Another platform needs its folder from the original, and its line in `pubspec.yaml`.
