# Skip Player 0.1 (test build)

## Build
1. Create a GitHub repository and upload everything in this folder, keeping the `.github` folder.
2. Open the Actions tab and wait for the `build` run.
3. Download the `windows` or `android` artifact. On Windows, unzip all of it and run `skip_player.exe`.

## Skip Intro
Chapters named Intro, Opening or OP are used automatically. Otherwise, play to the start of the intro,
press the first mark button, play to the end and press the second. It applies to the whole folder.

## Test auto-detection (Windows)
Install Python 3.10+ and Chromaprint (put `fpcalc.exe` on PATH), then:
`python tools\detect_intro.py "C:\path\to\season"`
Compare the printed times with the real intros.
