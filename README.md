<p align="center"><img src="docs/icon.png" width="128" alt="Pulpo app icon: a coral octopus waving"></p>

# Pulpo

A small 3D octopus that lives on your Mac's desktop. It follows your pointer at its own pace, sits down next to it, and joins in with what you do: it slaps where you click, pushes the files you drag, climbs along when you scroll, and naps when you leave it alone.

![All animations side by side](docs/clips.gif)

- **Native and small:** plain Swift and Metal, no dependencies, about 27 MB of memory.
- **No permissions:** it never asks for Accessibility, Screen Recording or Input Monitoring.
- **Private:** no network access, no analytics. Settings stay on your Mac.

## Getting started

You need macOS 14 or later and Xcode (or its command line tools). There is no ready-made download yet.

```bash
git clone git@github.com:Antim8/pulpo.git
cd pulpo
./build.sh && open build/Pulpo.app
```

To keep it, drag `build/Pulpo.app` into Applications. To remove it, quit Pulpo and delete the app.

Pulpo has no Dock icon. Look for the 🐙 in the menu bar:

| Menu item | What it does |
|---|---|
| Pause / Resume | Hides the octopus and stops all animation |
| Pause Shortcut | ⌃⌥⌘P pauses and resumes in every app; pick another one or turn it off |
| Colour | Coral, Lagoon, Grape, Mango or Deep Sea |
| Size | Small, Medium or Large |
| Sounds | Small bubble sounds, off at first |
| Hide in Full Screen | Stays away from full-screen films, games and slides, on at first |
| Start at Login | Opens Pulpo when you log in, off at first. Move the app to Applications before you turn this on |
| Quit Pulpo | Quits |

## What it reacts to

| You | Pulpo |
|---|---|
| Move a little | Stays seated and watches the pointer |
| Move away | Crawls, hops or jets after you, depending on the distance, then sits down beside the pointer |
| Point at something underneath it | Steps aside |
| Click | Slaps the click point; from far away it leaps over first |
| Click 5 times fast | Cheers with stars and rainbow skin |
| Right-click | Squirts ink at the click point; if a menu opens, it squirts away from it |
| Middle-click | Twirls |
| Open any menu | Shrinks to half size and sits beside it and its submenus until the menu closes |
| Scroll | Climbs a strand of kelp that moves with the page |
| Drag a file | Gets behind it and pushes, and is proud when you drop it |
| Select text | Moves out of the way, behind the selection |
| Drag anything else | Holds on and dangles |
| Shake gently / hard | Shows colour waves / turns pale and dizzy |
| Change the volume / mute | Sings / covers its mouth |
| Start an app | Juggles pearls until the app is ready |
| Pause for a few seconds | Settles, strolls around the pointer, waves, looks around, scratches, juggles or plays rock |
| Move to another display | Dives, then pops up beside the pointer over there |
| Watch something in full screen | Hides, then comes back with a wave |
| Do nothing for 20 seconds | Yawns and naps; wakes with a jump when you leave |

### Reduce Motion

When *Reduce Motion* is on in System Settings → Accessibility, Pulpo does not run after the pointer. It fades out when you leave and fades in beside the pointer once it rests. Only small gestures in place remain: slapping, waving, looking around, scratching, yawning and covering its mouth.

## How it works

There are no sprites or model files. A small rig, one body and eight arms, is posed in code for every frame and drawn with Metal in a transparent window that ignores the mouse.

1. **Watch.** macOS reports mouse buttons, scrolling, menus, app launches and volume changes. The pointer position is read once per frame.
2. **Decide.** The octopus has its own position. It notices when you leave, picks a side to sit on, and chooses to crawl, hop or jet by speed.
3. **Pose.** Continuous states such as walking, pushing and napping are blended. One-shot clips such as a slap go on top.
4. **Follow through.** While crawling, each arm tip stays planted until the body has moved past it. Every arm joint chases its goal, the tip slowest, so clips blend without snapping.
5. **Draw.** One mesh for solid parts and one for see-through effects. It draws 120 frames per second for fast moves, 60 while crawling, 30 to 60 when seated and 15 when napping. In Low Power Mode it stays at 60 or less, and it stops while the display is off or the screen is locked.

On an M1 Pro it uses about 7 % of one CPU core when seated, 3 % when napping, 16 % while crawling and up to 25 % while it hops after a pointer that never stops. macOS needs extra time to put the moving window on the screen.

| File | Contents |
|---|---|
| `Sources/Octopus.swift` | Behaviour, movement, rig, face, particles |
| `Sources/Clips.swift` | One-shot animations and the pose they change |
| `Sources/Mesh.swift` | Tubes, balls and stars that everything is made of |
| `Sources/Renderer.swift` | Metal renderer and shader |
| `Sources/App.swift` | Window, system events, menu bar |
| `Sources/Windows.swift` | Finds open menus and full-screen windows |
| `Sources/Shortcut.swift` | Keyboard shortcut for pausing |
| `Sources/Volume.swift`, `Sources/Sounds.swift` | Volume watcher, computed sounds |
| `Sources/Dev.swift` | Self-test, icon and animation overview |

## Development

`./build.sh` compiles, runs the self-test, renders the icon and signs the app for this Mac. The self-test plays every animation and checks the behaviour: following, sitting, hitting the click point, pushing from behind, staying on the screen, making room for menus and selected text, recognising full screen, changing displays, the shortcut, Reduce Motion, napping and waking.

```bash
build/Pulpo.app/Contents/MacOS/Pulpo --self-test
```

To add an animation, add a case to `Clip` in `Clips.swift`, give it a length and a pose, and list it in `Dev.swift` so that it is tested and shown in the overview.

To refresh the overview picture (needs [ffmpeg](https://ffmpeg.org)):

```bash
build/Pulpo.app/Contents/MacOS/Pulpo --frames build/frames
ffmpeg -y -framerate 25 -i build/frames/%03d.png -vf "scale=1080:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=160[p];[b][p]paletteuse=dither=bayer:bayer_scale=4" docs/clips.gif
```

## Known limits

- It hides within about a second after something goes full screen. It stays visible in Split View.
- Apps that draw their own menus do not report them to macOS, so Pulpo stays big there.
- The app is signed for local use only. A copy you send to another Mac is blocked at first launch.

Plans and ideas are in the [issues](https://github.com/Antim8/pulpo/issues).

## Credits

The idea of an animal that keeps your pointer company comes from [catcursor.space](https://catcursor.space). Pulpo is an independent project: its character, animations, code and sounds are its own.

No licence has been chosen yet.
