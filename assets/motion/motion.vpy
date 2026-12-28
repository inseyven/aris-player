# Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
# ARIS - smooth motion at its best (Windows): frames made between each two
# by RIFE (a neural network, on the GPU through Vulkan), run by mpv's
# VapourSynth filter. ARIS says in user_data: "matrix;range;num;den;uhd;model
# folder": num/den pictures for each of the video's (its rate the screen's, or
# a half or a third of it), above 1080p its flow worked out at half the size.
import vapoursynth as vs

core = vs.core
matrix, color_range, num, den, uhd, model = user_data.split(';', 5)
clip = video_in

rgb = core.resize.Bicubic(clip, format=vs.RGBS, matrix_in_s=matrix, range_in_s=color_range)

# a cut: nothing made between two shots (RIFE reads _SceneChangeNext), told
# by how much a small grey picture changes from one frame to the next
small = core.resize.Bilinear(clip, 128, 72, format=vs.GRAYS, matrix_in_s=matrix, range_in_s=color_range)
stats = core.std.PlaneStats(small, small[1:] + small[-1])

def mark(n, f):
    out = f[0].copy()
    out.props['_SceneChangeNext'] = 1 if f[1].props['PlaneStatsDiff'] > 0.12 else 0
    return out

rgb = core.std.ModifyFrame(rgb, [rgb, stats], mark)
rgb = core.rife.RIFE(rgb, model_path=model, factor_num=int(num), factor_den=int(den), uhd=uhd == '1', sc=True,
                     gpu_thread=2)

out = core.resize.Bicubic(rgb, format=clip.format.id, matrix_s=matrix, range_s=color_range)
out.set_output()
