# Hardware

Machine-specific details for the two Fedora machines. Fedora setup is in `fedora.md`.

## Framework 13 (12th Gen Intel Core)

DMI reports `Laptop (12th Gen Intel Core)` with board version `A6`.

## Framework Desktop (Ryzen AI Max+ 395)

DMI reports `Desktop (AMD Ryzen AI Max 300 Series)`, board `FRANMFCP04`, BIOS `03.06`. This is
the `workstation` target.

| Component | Detail |
| --- | --- |
| CPU | AMD Ryzen AI Max+ 395, 16 cores / 32 threads, 5.19 GHz boost |
| GPU | Radeon 8060S (`1002:1586`), Strix Halo, `amdgpu`, ROCm target `gfx1151` |
| Memory | 62 GiB, unified: the iGPU allocates from system RAM |
| Disk | WD_BLACK SN850X 2 TB NVMe, one Btrfs pool with `root`, `home`, and a `/nix` subvolume |
| Kernel | 7.3.8 on Fedora 45, with 8 GB zram for swap |

### Shared memory and model size

The iGPU has no memory of its own, so how large a model can run is a question of what the driver
exposes, not of a separate VRAM budget:

```sh
cat /sys/class/drm/card1/device/mem_info_vram_total   # 512 MiB dedicated carve-out
cat /sys/class/drm/card1/device/mem_info_gtt_total    # ~31 GiB of shared memory
```

Out of the box that is about half of RAM, and weights are allocated from GTT. A q4 quant needs
roughly 0.6 GB per billion parameters plus KV cache, so a 30B model fits today and a 70B one does
not. Raising the ceiling is a boot-time argument, applied once with `grubby`:

```sh
sudo grubby --update-kernel=ALL --args="amdgpu.gttsize=<MiB> ttm.pages_limit=<4 KiB pages>"
```

Leave at least 8 GiB for the desktop itself. These are root-owned settings, documented rather
than managed by Home Manager, the same split as the sleep state. `nix/hardware/framework-desktop.nix`
runs Ollama with `acceleration = "rocm"`; if ROCm misbehaves on the iGPU, Vulkan is the fallback.

## Audio (Framework 13)

Two ALSA cards, both driven through PipeWire:

| Card | ID | Driver | What |
| --- | --- | --- | --- |
| 0 | `PCH` | `snd_hda_intel` + `snd_hda_codec_idt` | Internal speakers, headphones, internal mic array |
| 1 | `V2` | `snd_usb_audio` | Universal Audio Volt 2 (`2b5a:0021`), USB Audio Class 2 |

### Internal mic gain quirk

The codec amplifies the internal mic twice, and both stages default to maximum:

| Control | numid | Range | At max |
| --- | --- | --- | --- |
| `Capture Volume` | 6 | 0-46, -16 dB min, 1 dB steps | +30 dB |
| `Internal Mic Boost Volume` | 9 | 0-3, 10 dB steps | +30 dB |

Together that is +60 dB into the ADC, which clips. Recorded at the default settings the
signal measured peak `0.0 dBFS`, RMS `-0.47 dB`, and `flat factor 42`, a square wave, so
anything capturing this input gets distortion instead of level. Playback is unaffected,
which makes it look like a downstream or app problem rather than a gain problem.

`nix/audio.nix` installs a systemd user unit that zeroes numid 9 at login. WirePlumber only
manages `Capture Volume`, so the preamp boost is outside its volume model and never appears
in a mixer GUI. `pwvucontrol` and friends show the node at 100% / 0.00 dB while the boost sits
on top of it.

This card also cannot resolve mixer controls by name, so `amixer` has to use numids:

```sh
amixer -c PCH cget numid=9        # Internal Mic Boost Volume
amixer -c PCH cset numid=9 0
amixer -c PCH cget numid=6        # Capture Volume
```

The source node reports `Base Volume: 10%`, so anywhere above that PipeWire leaves the ADC at
maximum and attenuates in software. Adjust the hardware control directly when noise headroom
matters; pulling the desktop slider down mostly scales an already-hot signal.

Measure the real signal instead of trusting the sliders:

```sh
pw-record --target alsa_input.pci-0000_00_1f.3.analog-stereo /tmp/t.wav
ffmpeg -i /tmp/t.wav -af astats -f null -
```

`flat factor` above zero plus peaks at `0.0 dBFS` means clipping.

### Volt 2

Universal Audio Volt 2 (`2b5a:0021`), the USB audio interface. Card `V2`, driven by
`snd_usb_audio`, USB Audio Class 2. It supports 44.1, 48, 88.2, 96, 176.4 and 192 kHz, and
`nix/audio.nix` lists exactly those as `default.clock.allowed-rates` so it never gets
resampled. Playback is one stereo device (S32_LE, 2 ch). Capture is split by UCM into two
independent mono sources, `Mic1` and `Mic2`.

It exposes no software mixer controls, so input gain is the physical knob. With no mic
attached both inputs still appear as sources and read about `-76 dBFS`, which means it can
quietly become the default input while hearing nothing. Confirm a mic is plugged into the
input before blaming PipeWire for a quiet recording.

## Bluetooth

AirPods Pro 2 are paired and managed by `librepods` (`nix/packages.nix`). `/etc/bluetooth/main.conf`
sets `DeviceID = bluetooth:004C:0000:0000` so the host identifies as an Apple device, which is
what unlocks the higher-quality mic path. See `fedora.md` for the restart and re-pair steps.
