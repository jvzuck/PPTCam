# PPTCam

**Your PowerPoint slide show as a camera, for Zoom, Teams and Meet.** Present from Presenter View with your notes in front of you, and switch between slides and your own video just by moving through your deck.

![PPTCam icon](PPTCam.ico)

## Set up (once)

1. Download **[PPTCamSetup.exe](https://github.com/jvzuck/PPTCam/releases/latest/download/PPTCamSetup.exe)** and run it.
   - Windows may warn "Windows protected your PC" because PPTCam isn't digitally signed. Click **More info**, then **Run anyway**.
2. Restart Zoom or Teams if it was open, and choose **PPTCam** as your camera.

## Use

1. **Open your deck.** People see its first slide.
2. **Start your slide show.** People see it live. On a single screen, start it with **Alt+F5** to get your notes in Presenter View.
3. **End the show.** They see the first slide again.

That's all there is. PPTCam runs quietly from its icon by the clock.

> **While you're using this camera, people see the first slide of whatever deck you have open.** With no deck open, they see a "Starting soon" card.

### Keeping Zoom in view on one screen

- **With your notes:** start the show with **Alt+F5**, then make the Presenter View window smaller and put Zoom beside it.
- **Without notes:** in PowerPoint, choose **Slide Show > Set Up Slide Show > Browsed by an individual (window)**. The show runs in an ordinary window. Make it as large as you comfortably can, because a small window looks softer to your audience.

Other windows can cover the slides and people will still see them, but don't minimize the slide show. Keys and clickers go to whichever window you clicked last, so after using Zoom, click the title bar of your PowerPoint window before you move on, or use the slide keys below.

### Changing slides while Zoom is in front

During a slide show, **Page Down** and **Page Up** move your slides whichever app you're using. Most clickers send these keys, so they work too. The keys go back to normal when the show ends.

Until then, they won't scroll other programs, such as the Zoom chat. To use different keys, open PPTCam's window and choose them under **Next slide** and **Previous**. On a laptop, try **Ctrl+Alt+Right** and **Ctrl+Alt+Left**. Choose **None** to turn a key off.

### Putting yourself on a slide

In PowerPoint, choose **Insert > Cameo** and size it however you like. Fill the whole slide with it for the moments when you want to stop and talk. To pick which webcam it uses, click the Cameo, open the **Camera Format** tab and use the arrow under **Preview**.

Cameo needs PowerPoint for Microsoft 365.

### If your video doesn't appear on the slide

Only one program can use a webcam at a time, and PowerPoint needs it. Choose PPTCam as the camera in Zoom or Teams, then start your slide show again. PPTCam warns you if it sees this happening.

## Uninstall

1. Close Zoom, Teams and anything else that might be using the camera.
2. Open **Settings > Apps > Installed apps** (Windows 10: **Apps & features**), find **PPTCam** and choose **Uninstall**.

This also removes the PPTCam camera from Zoom and Teams. If Windows asks you to restart, something was still using the camera, and the restart finishes the job.

One small settings file stays behind in `%APPDATA%\PPTCam`. It's harmless, and you can delete that folder. If you reinstall without deleting it, tick **Start PPTCam with Windows** yourself in PPTCam's window.

## How it differs from SlideCam

[SlideCam](https://github.com/jvzuck/SlideCam) puts slides over your webcam with see-through areas, works with Google Slides, and switches views with keys. PPTCam leaves all of that to PowerPoint. Both can be installed at the same time.

## Building

The GitHub Action builds `softcam.dll` (the camera, renamed "PPTCam" with its own ID and frame buffer). The code that captures the slide show is in `PptCapture.pbi`, which is compiled into PPTCam.

1. Push the repo. The Action uploads `softcam.dll` as a build artifact.
2. Put the 64-bit `softcam.dll` next to `PPTCam.pb`, and compile it with PureBasic 6.x (x64, thread-safe, DPI aware).
3. Commit the result as `release/PPTCam.exe` and push. The Action builds the installer and publishes a release. The version comes from `#APP_VERSION` in `PPTCam.pb`.

`PPTCam.exe --tray` starts without opening the window. `PPTCam.exe --quit` closes the running copy. `PPTCam.exe --next` and `PPTCam.exe --previous` move the slides, for Loupedeck buttons and similar.

## License

MIT. See [LICENSE](LICENSE). Uses [Softcam](https://github.com/tshino/softcam) (MIT).
