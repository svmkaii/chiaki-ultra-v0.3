// SPDX-License-Identifier: LicenseRef-AGPL-3.0-only-OpenSSL
// Replay 120 low-delay (no B frames) samples from a local elementary stream.
// Pacing the consumer every N packets simulates a delayed frame thread.
#include <chiaki/ffmpegdecoder.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int wakes, observations, pressure, sample_count;
static int64_t newest;
static void ready(ChiakiFfmpegDecoder *dec, void *u) { (void)dec; (void)u; ++wakes; }
static void note(int64_t pts, uint64_t t) { if(t) ++sample_count; newest=pts; }
static void observe(uint64_t us, bool complete, bool full) {
    (void)us;
    observations+=complete;
    pressure+=full;
}
#define REQUIRE(x) do { if(!(x)) { fprintf(stderr, "line %d: %s\n",__LINE__,#x); return 1; } } while(0)
int main(int argc,char **argv) {
    REQUIRE(argc==5);
    FILE *f=fopen(argv[1],"rb");
    REQUIRE(f);
    fseek(f,0,SEEK_END);
    int size=ftell(f);
    rewind(f);
    uint8_t *bytes=calloc(size+AV_INPUT_BUFFER_PADDING_SIZE,1);
    REQUIRE(bytes && fread(bytes,1,size,f)==(size_t)size);
    fclose(f);
    const int avc=!strcmp(argv[2],"avc"), stride=atoi(argv[3]);
    REQUIRE(stride>0 && stride<=12 && !(120%stride));
    const char *hw=strcmp(argv[4],"cpu") ? argv[4] : NULL;
    ChiakiFfmpegDecoder decoder={0};
    ChiakiLog log;
    chiaki_log_init(&log,CHIAKI_LOG_ERROR,chiaki_log_cb_print,NULL);
    extern AVBufferRef *lab_device(void);
    AVBufferRef *device=hw ? lab_device() : NULL;
    REQUIRE(!hw || device);
    REQUIRE(chiaki_ffmpeg_decoder_init(&decoder,&log,avc ? CHIAKI_CODEC_H264 : CHIAKI_CODEC_H265,
            60,hw,device,ready,NULL)==CHIAKI_ERR_SUCCESS);
    decoder.observe=observe;
    decoder.on_sample=note;
    enum AVCodecID codec=avc ? AV_CODEC_ID_H264 : AV_CODEC_ID_HEVC;
    AVCodecParserContext *p=av_parser_init(codec);
    AVCodecContext *ctx=avcodec_alloc_context3(avcodec_find_decoder(codec));
    REQUIRE(p && ctx);
    int count=0, shown=0, stale=0, at=0;
    while(count<120 && at<size) {
        int n=0;
        uint8_t *packet=NULL;
        int used=av_parser_parse2(p,ctx,&packet,&n,bytes+at,size-at,AV_NOPTS_VALUE,AV_NOPTS_VALUE,0);
        REQUIRE(used>=0 && (used || n));
        at+=used;
        if(!n) continue;
        REQUIRE(chiaki_ffmpeg_decoder_video_sample_cb(packet,n,0,false,&decoder));
        ++count;
        if(count%stride) continue;
        REQUIRE(wakes==shown+1);
        int32_t dropped=0;
        ChiakiFfmpegFrame out=chiaki_ffmpeg_decoder_pull_frame(&decoder,&dropped);
        REQUIRE(out.frame && out.frame->pts==newest);
        REQUIRE(!hw || out.frame->hw_frames_ctx);
        REQUIRE(dropped==stride-1);
        stale+=dropped; ++shown;
        av_frame_free(&out.frame);
        REQUIRE(!decoder.pressure_frame && !decoder.wake_queued);
    }
    // Simulate damaged pressure frames while the decoder queue is empty.
    // A corrupt frame never enters the renderer and the next valid frame
    // carries the exact count, once.
    for (int i=0;i<3;i++) {
        decoder.pressure_frame=av_frame_alloc();
        REQUIRE(decoder.pressure_frame);
        if (i==0) decoder.pressure_frame->flags=AV_FRAME_FLAG_CORRUPT;
        if (i==1) decoder.pressure_frame->decode_error_flags=FF_DECODE_ERROR_MISSING_REFERENCE;
        int32_t dropped=-1;
        ChiakiFfmpegFrame result=chiaki_ffmpeg_decoder_pull_frame(&decoder,&dropped);
        if (i<2) REQUIRE(!result.frame && dropped==0);
        else REQUIRE(result.frame && dropped==2 && !decoder.frames_lost);
        av_frame_free(&result.frame);
    }
    av_parser_close(p);
    avcodec_free_context(&ctx);
    chiaki_ffmpeg_decoder_fini(&decoder);
    free(bytes);
    REQUIRE(count==120 && observations==count && sample_count==count);
    REQUIRE(stride<4 || pressure>0);
    printf("%s %s stride=%d packets=%d wakes=%d latest=%d stale=%d pressure=%d OK\n",
           argv[2],argv[4],stride,count,wakes,shown,stale,pressure);
    return 0;
}
