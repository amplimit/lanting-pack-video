# Lanting Pack Video

The video pack of [Lanting](https://github.com/amplimit/lanting): with it an
agent takes a video apart, a file in its workspace, one sent in a chat, or a
URL. It reads the captions, or has the sound transcribed by Lanting's
`transcribe`, looks at timestamped frames and contact sheets with
`view_image`, and cuts clips.

Most models take still images only, and what to take from a video depends on
the task, so Lanting leaves it to the agent. A model that watches the whole
video answers better: the skill has the agent use Lanting's `watch_video`
first where the gateway has it ([evaluation](https://github.com/amplimit/lanting-pack-video/blob/main/eval/RESULTS.md)).

It installs the [`/watch` scripts](https://github.com/bradautomates/claude-video)
of claude-video, yt-dlp and a static ffmpeg, a command, `lanting-watch`, that
runs them in Lanting's sandbox, and a skill (`SKILL.md`) that says when and how
to use it.

## Install

Needs Lanting 0.4.5 or later on x86_64 or aarch64, a system with glibc 2.28 or
later and Python 3.11 or later (Debian 12, Ubuntu 24.04), 750 MB of free disk
during the install (about 300 MB of it stays), and network access to github.com
and files.pythonhosted.org. It installs no system packages.

```bash
sudo lanting pack install video
```

Then enable it, as the operator, for each agent that should use it: the
agent's settings page, **More**, **packs**. That places the skill in the agent's
workspace, raises its limits to 512 MB of memory and 128 processes where they
are lower, and restarts it. A role that allows less has to be raised first.
Neither step restarts the gateway.

The agent needs the `shell` tool, a model that takes images to look at frames,
and `[transcription]` set up in the gateway for speech without captions.

To check, send the agent a short video and ask what is said and shown in it.

`sudo lanting pack update video` installs a newer release. Agents use it once
they are restarted; until then they keep the version they started with, which
stays on disk until the next update. An update that fails leaves the installed
version working. An agent keeps the skill's text it got when the pack was
enabled for it: disable and enable the pack to renew it. Sites change and break older versions of yt-dlp: if downloads
start to fail, look for a newer release.

## Network

Files need no network. For a URL, yt-dlp downloads from the agent's sandbox,
with the agent's own network access: with none it fails, and with allowed
domains only (the default) the owner is asked about each new domain, the site's
and those its video comes from. YouTube turns many servers away ("Sign in to
confirm you're not a bot"), and then the file has to be sent instead.

## Gemini

Optional: an agent whose owner gives it the secret `GEMINI_API_KEY` and allows
`generativelanguage.googleapis.com` can have Google's Gemini watch a whole video
(`lanting-watch --engine gemini`). That sends the video to Google. Without the
secret it is off. Lanting's own `watch_video` needs no key in the sandbox.

## Remove

```bash
sudo lanting pack remove video
```

Disable the pack for its agents too, which takes the skill out of their
workspaces.

## From an install made by setup.sh

Before 0.1.0 this pack was installed with `sudo ./setup.sh`, mounts written in
`config.toml` and `SKILL.md` copied by hand. To hand such an install to
`lanting pack` (the browser pack beside it goes the same way, in the same go):

1. `sudo lanting pack install video`. It takes over `/opt/lanting/ffmpeg` and
   `/opt/lanting/watch`; agents that are running keep what they have.
2. For each agent that has the skill, remove the skill `video` (on its skills
   page, or by moving `skills/video` out of its workspace), then enable the pack.
   Enabling leaves a `skills/video` that is there as it is, with the old text.
3. Take the `[[extra_mounts]]` of `/opt/lanting/ffmpeg` and
   `/opt/lanting/watch` out of `config.toml`, which the gateway reads when it
   next restarts. Until then they do no harm, and neither does the pack's entry
   in `/etc/lanting/components.toml`.

## From source

The pack is this repository; its archive is made with `git archive`:

```bash
git archive --prefix=lanting-pack-video/ -o lanting-pack-video.tar.gz HEAD
sudo lanting pack install ./lanting-pack-video.tar.gz --unsigned-ok
```

`setup.sh` says what goes where and pins every download by version and SHA-256.
`lanting_watch.py` says what it changes in how the /watch scripts run.

To release, set `version` in `pack.toml` and `pack_version` in `SKILL.md`, and
push the tag `v<version>`: the workflow builds, signs and publishes the archive.

## License

Apache License, Version 2.0. See [LICENSE](LICENSE), and [NOTICE](NOTICE) for
the third-party software. The archive ships none of the programs: `setup.sh`
downloads them from their makers.

- **claude-video** is MIT, **yt-dlp** the Unlicense, **yt-dlp-ejs** Unlicense,
  MIT and ISC. The DejaVu font in `fonts/` is under the Bitstream Vera and Arev
  licences.
- **ffmpeg** is an LGPL v3 build of
  [FFmpeg-Builds](https://github.com/FFmpeg-Builds/FFmpeg-Builds), without the
  GPL-only encoders (x264, x265): clips are encoded with OpenH264. If you pass
  the binaries on yourself, in a machine image say, the LGPL's terms apply to
  you: hand on the licence texts installed beside them, offer the corresponding
  source, and add the notices of the libraries linked in (`ffmpeg -buildconf`
  lists them). Patents on H.264, HEVC and AAC may apply in some countries
  whatever the copyright licence.
