// SPDX-License-Identifier: LicenseRef-AGPL-3.0-only-OpenSSL
extern "C" {
#include <libavcodec/avcodec.h>
#include <libavutil/hwcontext_vulkan.h>
#include <libplacebo/vulkan.h>
#include <libplacebo/renderer.h>
#include <libplacebo/shaders/custom.h>
}
#define PL_LIBAV_IMPLEMENTATION 0
#include <libplacebo/utils/libav.h>
#include "ultragpu.h"
#include "ultrabench.h"
extern "C" AVBufferRef *lab_device() {
    static QTextStream log(stderr);
    static Ultra::Lab lab(log);
    if (!lab.init()) return nullptr;
    return lab.dev;
}
