# kingloot

Fast, local **GTFOBins** lookup and privilege-escalation enumeration for CTFs · straight from your terminal, no browser required.

Companion tool to [kingshells](#).

## Why

Mid-CTF, going to GTFOBins.github.io, searching for a binary, scrolling through techniques, and copying the right one by hand is slow. `kingloot` clones the real GTFOBins dataset locally and gives you instant, filterable lookups and host enumeration from the same terminal session you're already using.

## Features

- **Offline after setup** · clones the actual [GTFOBins](https://gtfobins.github.io/) dataset once, then works with zero internet.
- **Context-aware lookups** · filter by `sudo`, `suid`, `capabilities`, `unprivileged`, etc. instead of scrolling through every technique.
- **One-shot host enumeration** · `-e` checks your current SUID binaries, `sudo -l` rights, and capabilities, then cross-references them against the local database automatically.
- **Version-suffix resolution** · recognizes `python3.11`, `perl5.36`, `gcc-12`, `php8` and similar version-suffixed binaries as their base GTFOBins entry.
- **Single-file install** · the whole tool is one `.sh` file; it self-installs its own parser on first run.

## Requirements

- `bash`
- `git`
- `python3`
- `python3-yaml` (PyYAML)

On Debian/Kali:
```bash
sudo apt install git python3 python3-yaml
```

## Install

```bash
chmod +x kingloot.sh
sudo mv kingloot.sh /usr/local/bin/kingloot
kingloot -u   # first run: clones the GTFOBins dataset
```

## Usage

```
kingloot -u                 Download/update the local GTFOBins database
kingloot -l [filter]        List known binaries (optional filter)
kingloot -s <binary> [ctx]  Show techniques for a binary (optional context:
                             sudo/suid/capabilities/unprivileged/...)
kingloot -e                 Enumerate this host and cross-reference GTFOBins
kingloot -h                 Show this help
```

### Examples

Look up every known technique for a binary:
```bash
kingloot -s find
```

Filter to just the technique you can actually use:
```bash
kingloot -s find sudo
```
```
## shell [sudo]
find . -exec /bin/sh \; -quit
```

Search for binaries by name:
```bash
kingloot -l python
```

Scan the current host and get only the binaries with a real, known exploit:
```bash
kingloot -e
```
```
[SUID binaries with known GTFOBins entries]
  [+] find  (run: kingloot -s find suid)

[Sudo rights with known GTFOBins entries]
  [+] vim   (run: kingloot -s vim sudo)
```

## How it works

- `kingloot -u` does a shallow `git clone` of [GTFOBins.github.io](https://github.com/GTFOBins/GTFOBins.github.io) into `~/.kingloot/gtfobins`. Each entry is a YAML file describing techniques (`shell`, `sudo`, `suid`, `file-read`, `file-write`, etc.) and the contexts they apply in.
- A small Python/PyYAML parser (`~/.kingloot/parse.py`) is written to disk on first run to read that YAML. It's regenerated automatically if `kingloot.sh` ships an updated parser.
- `kingloot -e` runs `find`/`sudo -ln`/`getcap` locally, builds a one-pass map of every binary's known contexts, then reports only the intersection · binaries you actually have elevated access to **and** that have a documented exploit.

## Keeping the database current

```bash
kingloot -u
```
Pulls the latest GTFOBins entries. Safe to run anytime, including mid-CTF if you have connectivity.

## Roadmap

- `-w` · LOLBAS lookups for Windows targets
- Ranked `-e` output (SUID shell > sudo file-write > capabilities, etc.)

## License

MIT
