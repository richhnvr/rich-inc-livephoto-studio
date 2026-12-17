# Third-Party Licenses & Notices

LivePhoto Studio (Rich inc.) is licensed under the **MIT License** (see [LICENSE](LICENSE)).
The local KI features integrate or invoke the following open-source components, all of which are compatible with distributing LivePhoto Studio under the MIT License:

## 1. Frame-Interpolation (RIFE)
- **rife-ncnn-vulkan** — Copyright (c) 2020 nihui  
  License: **MIT License**  
  Source: https://github.com/nihui/rife-ncnn-vulkan
- **Practical-RIFE / RIFE v4.26 Model Architecture & Weights** — Copyright (c) 2021 hzwer  
  License: **MIT License**  
  Source: https://github.com/hzwer/Practical-RIFE
- **Tencent ncnn** — Copyright (c) 2017 THL A29 Limited, a Tencent company  
  License: **BSD 3-Clause License**  
  Source: https://github.com/Tencent/ncnn

## 2. Audio Stem-Separation & Signal Processing (Optional lokale Python-KI-Runtime)
- **Demucs (`htdemucs`)** — Copyright (c) Meta Platforms, Inc. and affiliates  
  License: **MIT License**  
  Source: https://github.com/facebookresearch/demucs
- **PyTorch (`torch`)** — Copyright (c) PyTorch Contributors  
  License: **BSD 3-Clause License**
- **NumPy & SciPy** — Copyright (c) NumPy / SciPy Developers  
  License: **BSD 3-Clause License**
- **Pillow** — Copyright (c) Secret Labs AB / Jeffrey A. Clark and contributors  
  License: **MIT-CMU (HPND) License**
- **lameenc** (optional Python wheel in user-managed runtime)  
  License: **LGPL-3.0** (dynamically imported in the optional Python runtime, not statically linked into LivePhoto Studio)

## 3. Externe CLI-Werkzeuge (nicht statisch gelinkt)
- **FFmpeg / FFprobe** (optional, lokal vom System oder aus dem separaten Laufzeitpaket als externer Subprozess aufgerufen)  
  License: **LGPL-2.1+ / GPL-2.0+** je nach lokaler Installation  
  Source: https://ffmpeg.org
