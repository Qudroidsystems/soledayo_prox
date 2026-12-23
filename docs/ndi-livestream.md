# SoleXpro over NDI: vMix, OBS and Qudroid

SoleXpro can send its output over the network with NDI. Livestream software sees it as a camera, so
the lyrics and Bible verses can go on the stream without a capture card.

SoleXpro sends two sources:

| NDI source | What it carries | Use it for |
|---|---|---|
| **SoleXpro Main** | The audience output exactly as the projector shows it (1920 × 1080, 30 fps) | Cutting to the slides full screen |
| **SoleXpro Lower Third** | The words of the live slide in a band near the bottom, with the song title or Bible reference above it, on a **see-through** background | Laying the words over the camera |

On the network they appear with the computer's name in front, for example
`STUDIO-MAC (SoleXpro Main)`.

## Turning it on in SoleXpro

1. Install the free **NDI Tools** (ndi.video/tools) or the **NDI 6 Runtime** on the SoleXpro computer.
   SoleXpro uses whichever NDI runtime is already there.
2. Click **NDI** in SoleXpro's top bar. A small "NDI output" window opens. It shows what is being
   sent, the frame rate and how many receivers are watching. Keep it open while streaming.
3. Click **NDI** again to stop. SoleXpro remembers the setting and turns NDI back on at the next start.

If the window shows "NDI is not installed", install NDI Tools and click NDI again.

Notes:

- The lower third follows **Clear**, **Black** and **Logo**: it disappears when any of them is on.
- Parallel Bible versions show only the main version on the lower third.
- Video sound is not sent over NDI. It still plays from the audience output.
- The computers must be on the same network. Wired is best. Some guest Wi-Fi networks block NDI.

## vMix (Windows)

vMix has NDI built in.

1. **Add Input › NDI / Desktop Capture**. Pick `… (SoleXpro Main)` and click OK.
2. Add another input and pick `… (SoleXpro Lower Third)`.
3. Put the lower third on the camera as an overlay. Click overlay **1** on the lower third input,
   or set it as a layer in the camera input's **Layers** settings.

vMix detects the transparency on its own: the camera shows through around the band. SoleXpro sends
straight alpha (not premultiplied), so leave the premultiplied box in **Input Settings › Colour
Adjust** unticked.

If the lower third shows a black background, check that the input is the "Lower Third" source and not
"Main".

## OBS Studio (Mac, Windows, Linux)

OBS needs the free **DistroAV** plugin, the successor to OBS-NDI.

1. Install the **NDI 6 Runtime** (ndi.link/NDIRedistV6Apple on Mac) if NDI Tools is not installed.
2. Install DistroAV from its GitHub releases page (on a Mac, the universal `.pkg`). Restart OBS.
   If an old "obs-ndi" plugin is installed, remove it first.
3. In a scene, click **+ › NDI™ Source**. Pick `… (SoleXpro Main)`.
4. In the camera scene, add another **NDI™ Source** with `… (SoleXpro Lower Third)` and keep it
   above the camera in the source list. The transparency works without a chroma key.
5. In the source's properties, **Latency mode: Low** keeps the words in step with the singing.

If no SoleXpro source appears, check that NDI is on in SoleXpro, that both computers are on the same
network, and that the firewall allows OBS.

## Qudroid Video Mixer

Qudroid finds both sources on its own and marks them as presentation sources, named "SoleXpro Main" and
"SoleXpro Lower Third". It can also follow and control SoleXpro through its hub (no NDI needed for
that). In Qudroid's presentation panel, tap SET and choose SOLEXPRO.

*NDI® is a registered trademark of Vizrt NDI AB.*
