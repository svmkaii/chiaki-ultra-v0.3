// SPDX-License-Identifier: LicenseRef-AGPL-3.0-only-OpenSSL
// Standalone comparison of the native Chiaki sample and pull path.
#include <chiaki/ffmpegdecoder.h>
#include <chiaki/time.h>
#include <libavcodec/avcodec.h>
#include <libavutil/pixdesc.h>
#include <stdio.h>
#include <stdlib.h>
#include <windows.h>
#include <psapi.h>

static int frames=0, errors=0;
static enum AVPixelFormat actual=AV_PIX_FMT_NONE;
static void drain(ChiakiFfmpegDecoder *dec, void *arg) {
    int32_t lost=0;
    ChiakiFfmpegFrame f=chiaki_ffmpeg_decoder_pull_frame(dec,&lost);
    if(f.frame) {
        ++frames;
        actual=f.frame->format;
        av_frame_free(&f.frame);
    }
    errors+=lost;
}
static uint64_t cpu_us(void) {
    FILETIME creation,finish,kernel,user;
    GetProcessTimes(GetCurrentProcess(),&creation,&finish,&kernel,&user);
    ULARGE_INTEGER k={.LowPart=kernel.dwLowDateTime,.HighPart=kernel.dwHighDateTime};
    ULARGE_INTEGER u={.LowPart=user.dwLowDateTime,.HighPart=user.dwHighDateTime};
    return (k.QuadPart+u.QuadPart)/10;
}
#ifdef MEASURE
static uint64_t api=0;
static void measure(uint64_t us,bool complete,bool discarded) {
    api+=us;
    if(complete) api=0;
}
#endif
int main(int argc,char **argv) {
    if(argc!=4) return 2;
    FILE *f=fopen(argv[1],"rb");
    if(!f) return 3;
    fseek(f,0,SEEK_END);
    int size=ftell(f);
    rewind(f);
    uint8_t *bytes=calloc(size+AV_INPUT_BUFFER_PADDING_SIZE,1);
    if(!bytes || fread(bytes,1,size,f)!=size) return 4;
    fclose(f);
    const char *hw=strcmp(argv[2],"cpu") ? argv[2] : NULL;
    ChiakiFfmpegDecoder decoder={0};
    ChiakiLog log;
    chiaki_log_init(&log,CHIAKI_LOG_ERROR,chiaki_log_cb_print,NULL);
    extern AVBufferRef *lab_device(void);
    bool shared=hw && !strcmp(hw,"vulkan");
    AVBufferRef *ctx=shared ? lab_device() : NULL;
    if(shared && !ctx) return 9;
    if(chiaki_ffmpeg_decoder_init(&decoder,&log,CHIAKI_CODEC_H265,60,hw,ctx,drain,NULL)!=CHIAKI_ERR_SUCCESS) return 5;
    fprintf(stderr,"%s threads %d\n",argv[3],decoder.codec_context->thread_count);
#ifdef MEASURE
    decoder.observe=measure;
#endif
    AVCodecParserContext *p=av_parser_init(AV_CODEC_ID_HEVC);
    AVCodecContext *parserctx=avcodec_alloc_context3(avcodec_find_decoder(AV_CODEC_ID_HEVC));
    int offset=0,i=0;
    uint64_t cpu=0;
    const int soak=getenv("ULTRA_SOAK")!=NULL;
    const int limit=soak ? 3620 : 120;
    HANDLE timer=soak ? CreateWaitableTimerExW(NULL,NULL,0x2,TIMER_ALL_ACCESS) : NULL;
    if(soak && !timer) return 10;
    uint64_t start=chiaki_time_now_monotonic_us();
    while(i<limit) {
        if(offset==size) {
            if(!soak) break;
            offset=0;
        }
        uint8_t *packet=NULL;
        int n=0;
        int used=av_parser_parse2(p,parserctx,&packet,&n,bytes+offset,size-offset,AV_NOPTS_VALUE,AV_NOPTS_VALUE,0);
        if(used<0 || (!used && !n)) return 6;
        offset+=used;
        if(!n) continue;
        if(soak) {
            int64_t delay=(int64_t)(start+((uint64_t)i*1000000)/60)-(int64_t)chiaki_time_now_monotonic_us();
            if(delay>0) {
                LARGE_INTEGER relative;
                relative.QuadPart=-10*delay;
                if(!SetWaitableTimer(timer,&relative,0,NULL,NULL,FALSE) || WaitForSingleObject(timer,2000)!=WAIT_OBJECT_0) return 11;
            }
        }
        if(i==20) cpu=cpu_us();
        uint64_t begin=chiaki_time_now_monotonic_us();
        if(!chiaki_ffmpeg_decoder_video_sample_cb(packet,n,0,false,&decoder)) return 7;
        uint64_t elapsed=chiaki_time_now_monotonic_us()-begin;
        if(i++>=20) {
            PROCESS_MEMORY_COUNTERS mem={0};
            GetProcessMemoryInfo(GetCurrentProcess(),&mem,sizeof(mem));
            printf("%s,%s,%d,%llu,%d,%d,%llu,%llu\n",argv[3],av_get_pix_fmt_name(actual),i,
                (unsigned long long)elapsed,frames,errors,(unsigned long long)(cpu_us()-cpu),(unsigned long long)mem.WorkingSetSize);
        }
    }
    if(timer) {
        CloseHandle(timer);
        fprintf(stderr,"%d samples paced in %llu us\n",i,(unsigned long long)(chiaki_time_now_monotonic_us()-start));
    }
    av_parser_close(p);
    avcodec_free_context(&parserctx);
    chiaki_ffmpeg_decoder_fini(&decoder);
    free(bytes);
    return frames>=limit-5 && !errors ? 0 : 8;
}
