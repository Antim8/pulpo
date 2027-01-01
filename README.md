<p align="center"><img src="docs/icon.png" width="128" alt="Pulpo app icon: a coral octopus waving"></p>

# Pulpo

A small 3D octopus that lives on your Mac's desktop. It follows your pointer at its own pace, sits down next to it, and joins in with what you do: it slaps where you click, pushes the files you drag, climbs along when you scroll, and naps when you leave it alone.

![All animations side by side](docs/clips.gif)

- **Native and small:** plain Swift and Metal, no dependencies, about 27 MB of memory.
- **No permissions:** it never asks for Accessibility, Screen Recording or Input Monitoring.
- **Private:** no analytics, and it goes online only when you choose *Check for Updates…*. Settings stay on your Mac. When it types along, macOS only tells it how many keys were pressed, never which. When it listens, it only knows that an app is recording; it never hears anything itself.

## Getting started

You need a Mac with Apple silicon and macOS 14 or later.

1. Download `Pulpo.zip` from the [latest release](https://github.com/Antim8/pulpo/releases/latest) and unpack it.
2. Drag Pulpo into Applications and open it. macOS blocks it the first time, because Apple has not checked it.
3. Choose **Open Anyway** in System Settings → Privacy & Security.

Later versions come with *Check for Updates…* in its menu. To remove it, quit Pulpo and delete the app.

To build it yourself you need Xcode or its command line tools:

```bash
git clone https://github.com/Antim8/pulpo.git
cd pulpo
./build.sh && open build/Pulpo.app
```

Pulpo has no Dock icon. Look for the 🐙 in the menu bar:

| Menu item | What it does |
|---|---|
| Pause / Resume | Hides the octopus and stops all animation. ⌃⌥⌘P does the same in every app |
| Hide in … | Stays away from the app you are using |
| Focus for 25 Minutes | It keeps still and the menu bar counts down; at the end it cheers and suggests a break |
| Play | Drop a shrimp for it to hunt, let it hide in a clam or fetch one out of a jar |
| Second Octopus | A friend that follows the first one and answers its gestures |
| Colour, Pattern, Hat, Size, Sounds | How it looks and whether you hear it |
| All Animations… | Every animation in a window, slowed down and with joints if you like |
| Settings… | Everything else |
| Check for Updates… | Looks for a new version, installs it and restarts |
| Quit Pulpo | Quits |

### Settings

- **General:** size, colour, pattern and hat with a live preview, the second octopus, sounds and their volume, start at login, whether it shows up in screenshots and video calls, and the pause shortcut.
- **Behaviour:** speed, distance to the pointer, size beside menus, when it naps and whether it does so in a corner or while the Mac is busy, turning see-through over text, the length of the focus timer, and a switch for every reaction.
- **Apps:** apps it stays away from, and whether it hides in full screen.

Three colours adapt: *Accent Colour* follows the Mac, *Camouflage* takes the colour of the desktop picture around it, and *Your Colour* is free. The hat *On Holidays* appears only around Halloween, Christmas and New Year.

Sounds are off at first. They stay silent while any app records, for example in calls.

Move the app to Applications before you turn on *Start at login*.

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
| Move slowly back and forth over it | Purrs, with hearts |
| Dictate or take a call | Puts on headphones and holds out a microphone while any app records |
| Type | Types along on a tiny keyboard |
| Shake gently / hard | Shows colour waves / turns pale and dizzy |
| Change the volume / mute | Sings / covers its mouth |
| Start an app | Juggles pearls until the app is ready |
| Run low on battery / connect the charger | Gets pale and sleepy / perks up with sparks |
| Pause for a few seconds | Settles, strolls around the pointer, waves, looks around, scratches, juggles or plays rock |
| Move to another display | Dives, then pops up beside the pointer over there |
| Watch something in full screen | Hides, then comes back with a wave |
| Keep the Mac busy, or let it get hot | Yawns, naps in a corner and stops drawing until there is power to spare. *Wake Pulpo* in the menu brings it back earlier |
| Do nothing for 20 seconds | Yawns and naps; wakes with a jump when you leave |

### Reduce Motion

When *Reduce Motion* is on in System Settings → Accessibility, Pulpo does not run after the pointer. It fades out when you leave and fades in beside the pointer once it rests. Only small gestures in place remain: slapping, waving, looking around, scratching, yawning and covering its mouth.

## How it works

There are no sprites or model files. A small rig, one body and eight arms, is posed in code for every frame and drawn with Metal in a transparent window that ignores the mouse.

1. **Watch.** macOS reports mouse buttons, scrolling, menus, app launches, volume and battery changes. The pointer position and the number of pressed keys are read once per frame.
2. **Decide.** The octopus has its own position. It notices when you leave, picks a side to sit on, and chooses to crawl, hop or jet by speed.
3. **Pose.** Continuous states such as walking, pushing and napping are blended. One-shot clips such as a slap go on top.
4. **Follow through.** While crawling, each arm tip stays planted until the body has moved past it. Every arm joint swings to its goal on a small spring, the tip slowest. The soft head stays behind when the body starts and swings on when it stops. Before running off, it crouches. Eyes and mouth change shape like in a blink.
5. **Draw.** One mesh for solid parts and one for see-through effects. The shader lets the arms grow out of the head without a seam and adds suckers, soft shade and the wet shine. It draws 60 frames per second whenever something moves, 30 at rest and 15 when napping. Each picture appears together with the window's new position, so it does not tremble on the way. It stops while the display is off or the screen is locked.

On an M1 Pro it uses about 6 % of one CPU core at rest, 3 % when napping, 10 % while it watches a moving pointer and up to 17 % while it follows one that never stops. A second octopus adds about half of that when both are seated. macOS needs extra time to put the moving window on the screen.

| File | Contents |
|---|---|
| `Sources/Octopus.swift` | Behaviour, movement, rig, face, particles |
| `Sources/Clips.swift` | One-shot animations and the pose they change |
| `Sources/Mesh.swift` | Tubes, balls and stars that everything is made of |
| `Sources/Renderer.swift` | Metal renderer and shader |
| `Sources/Looks.swift` | Patterns, hats, toys, camouflage |
| `Sources/App.swift` | System events, menu bar, focus timer |
| `Sources/Pet.swift` | One octopus with its window |
| `Sources/Settings.swift` | Stored settings and the settings window |
| `Sources/Gallery.swift` | Window with all animations, live preview |
| `Sources/Windows.swift` | Finds open menus and full-screen windows |
| `Sources/Shortcut.swift` | Keyboard shortcut for pausing |
| `Sources/Volume.swift`, `Sources/Microphone.swift`, `Sources/Power.swift`, `Sources/Load.swift` | Volume, microphone, battery and processor watchers |
| `Sources/Sounds.swift` | Sounds, computed in code |
| `Sources/Updates.swift` | Finds, checks and installs new versions |
| `Sources/Dev.swift` | Self-test, icon and animation overview |

## Development

`./build.sh` compiles, runs the self-test, renders the icon and signs the app for this Mac. The self-test plays every animation and checks the behaviour: following, sitting, hitting the click point, pushing from behind, staying on the screen, making room for menus and selected text, recognising full screen, changing displays, the shortcut, Reduce Motion, typing, petting, toys, the second octopus, napping and waking. GitHub runs the same script on every push to `main` and on pull requests.

```bash
build/Pulpo.app/Contents/MacOS/Pulpo --self-test
```

For other Macs, build for both processors and sign with an Apple Developer ID. Such a copy still has to be notarised:

```bash
ARCHS="arm64 x86_64" SIGN="Developer ID Application: …" ./build.sh
```

To publish a version, commit and push, then run:

```bash
./release.sh 0.2 "What is new"
```

It signs the download with a key from the keychain of the maintainer's Mac. Installed copies accept only updates signed with that key, so keep a backup of it.

To add an animation, add a case to `Clip` in `Clips.swift`, give it a length and a pose, and list it in `Dev.swift` so that it is tested and shown in the app and the overview.

To refresh the overview picture (needs [ffmpeg](https://ffmpeg.org)):

```bash
build/Pulpo.app/Contents/MacOS/Pulpo --frames build/frames
ffmpeg -y -framerate 25 -i build/frames/%03d.png -vf "fps=15,scale=840:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=160[p];[b][p]paletteuse=dither=none" docs/clips.gif
```

## Known limits

- Reacting to the microphone needs macOS 14.2.
- It hides within about a second after something goes full screen. It stays visible in Split View.
- Apps that draw their own menus do not report them to macOS, so Pulpo stays big there.
- *Camouflage* reads only the desktop pictures that come with macOS. With your own picture it uses a light or dark grey, because reading it could make macOS ask for permission.
- The app is not notarised by Apple, so macOS blocks it at first launch on another Mac.

Plans and ideas are in the [issues](https://github.com/Antim8/pulpo/issues). Contributions are welcome; by sending one you agree that it is published under the same licence as Pulpo.

## Credits

The idea of an animal that keeps your pointer company comes from [catcursor.space](https://catcursor.space). Pulpo is an independent project: its character, animations, code and sounds are its own.

## Licence

Copyright © 2026 Antim8. Pulpo is free software under the [GNU General Public License, version 3](LICENSE). You may use, change and share it. If you pass on a copy, changed or not, it stays under the same licence and its source code must be available.
