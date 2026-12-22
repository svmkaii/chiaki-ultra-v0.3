// SPDX-License-Identifier: LicenseRef-AGPL-3.0-only-OpenSSL
// Exercise the real video queue, frame assembler, FEC and HEVC parser with a
// deterministic clock. No console, socket, account data or GPU needed.
#include <chiaki/session.h>
#include <chiaki/time.h>
#include <chiaki/fec.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(x) do { if(!(x)) {fprintf(stderr,"line %d: %s\n",__LINE__,#x); exit(1);} } while(0)
static int reports, requests, delivered, substituted, last_lost;
static uint64_t clock_us = 10000000;
static ChiakiErrorCode report(ChiakiStreamConnection *s, ChiakiSeqNum16 a, ChiakiSeqNum16 b)
{ ++reports; return CHIAKI_ERR_SUCCESS; }
static ChiakiErrorCode request(ChiakiStreamConnection *s)
{ ++requests; return CHIAKI_ERR_SUCCESS; }
#define chiaki_time_now_monotonic_us() clock_us
#define chiaki_time_now_monotonic_ms() (clock_us / 1000)
#define stream_connection_send_corrupt_frame report
#define stream_connection_send_idr_request request
#include "takion.c"
#include "videoreceiver.c"

static ChiakiTakion transport;
static ChiakiVideoReceiver video;
static ChiakiSession session;
static ChiakiLog logger;
static ChiakiTakionAVPacket incoming;
static unsigned char expected[512*30], blocks[512*32];
static int source, parity, verify;
// HEVC I and P slice prefixes from the upstream bitstream fixtures.
static const uint8_t intra[]={0,0,0,1,0x28,1,0xac,0x25,0xcf,0x83,0xff,0x23};
static const uint8_t prev[]={0,0,0,1,2,1,0xd0,0x97,0x61,0x28,0x23,0x2d};
// Two negative pictures, only the previous picture is marked as used.
static const uint8_t two_refs[]={0,0,0,1,2,1,0xd0,0x9f,0xa0,0x28,0x23,0x2d};
static const uint8_t back6[]={0,0,0,1,2,1,0xd7,0x85,0x6a,0xae,0xa6,0x11};

static bool consume(uint8_t *p,size_t n,int32_t lost,bool recovered,void *ctx)
{
    ++delivered;
    last_lost=lost;
    if(recovered) ++substituted;
    if(verify) {
        CHECK(n==(size_t)source*30 && !memcmp(p,expected,n));
#ifndef BASELINE
        for(int i=0;i<64;i++) CHECK(p[n+i]==0);
#endif
    }
    return true;
}
static void dispatch(ChiakiTakionEvent *ev,void *ctx)
{
    CHECK(ev->type==CHIAKI_TAKION_EVENT_TYPE_AV);
    chiaki_video_receiver_av_packet(&video,ev->av);
}
static ChiakiErrorCode packet_copy(ChiakiTakionAVPacket *p,ChiakiKeyState *state,uint8_t *buf,size_t n)
{
    *p=incoming;
    p->data=buf;
    return CHIAKI_ERR_SUCCESS;
}
static void begin(void)
{
    memset(&transport,0,sizeof(transport));
    transport.cb=dispatch;
    transport.log=&logger;
    transport.av_packet_parse=packet_copy;
    memset(&session,0,sizeof(session));
    session.log=&logger;
    session.connect_info.ps5=true;
    session.connect_info.video_profile.codec=CHIAKI_CODEC_H265;
    session.video_sample_cb=consume;
    memset(&video,0,sizeof(video));
    chiaki_video_receiver_init(&video,&session,NULL);
    video.profile_cur=0;
    video.profiles_count=1;
    reports=requests=delivered=substituted=last_lost=0;
    verify=1;
}
static void finish(void)
{
    if(transport.video_queue_initialized) chiaki_reorder_queue_fini(&transport.video_queue);
    chiaki_video_receiver_fini(&video);
}
static void build(unsigned frame, unsigned k,unsigned m,const uint8_t *slice)
{
    source=k; parity=m;
    incoming=(ChiakiTakionAVPacket){.frame_index=frame,.is_video=true,
        .units_in_frame_total=k+m,.units_in_frame_fec=m,.data_size=32};
    for(unsigned i=0;i<k*30;i++) expected[i]=(uint8_t)(i*13+frame);
    memcpy(expected,slice,sizeof(intra));
    for(unsigned i=0;i<k;i++) {
        blocks[i*32]=blocks[i*32+1]=0;
        memcpy(blocks+i*32+2,expected+i*30,30);
    }
    if(m) CHECK(chiaki_fec_encode(blocks,32,32,k,m)==CHIAKI_ERR_SUCCESS);
}
static void send_unit(int base,int unit)
{
    unsigned char *buf=malloc(32);
    CHECK(buf);
    memcpy(buf,blocks+unit*32,32);
    incoming.packet_index=(uint16_t)(base+unit);
    incoming.unit_index=unit;
    takion_handle_packet_av(&transport,TAKION_PACKET_TYPE_VIDEO,buf,32);
}
static int wait_ms(void)
{
    int ms=0;
    while(transport.video_queue.count && ms<100) {
        ++ms;
        clock_us+=1000;
        takion_av_queues_flush_with_timeout(&transport);
    }
    CHECK(ms<100);
    return ms;
}
int main(void)
{
    chiaki_log_init(&logger,0,NULL,NULL);
    for(int gaps=1; gaps<=2; ++gaps) {
        begin();
        build(1,19,gaps,intra);
        for(int i=0;i<source+parity;i++)
            if(i!=2 && !(gaps==2 && i==11)) send_unit(60,i);
        int ms=wait_ms();
        CHECK(delivered==1 && !last_lost && !reports);
        printf("FEC missing=%d post-arrival wait=%d ms, exact payload OK\n",gaps,ms);
#ifndef BASELINE
        CHECK(ms==0);
#endif
        finish();
    }
    begin();
    build(1,4,1,intra);
    for(int i=0;i<4;i++) send_unit(100,i);
    CHECK(delivered==1);
    build(2,4,1,prev);
    for(int i=0;i<5;i++) send_unit(105,i);
    int ms=wait_ms();
    printf("tail parity missing, next frame wait=%d ms\n",ms);
    CHECK(delivered==2 && !reports);
#ifndef BASELINE
    CHECK(!ms);
#endif
    finish();

    begin();
    build(1,4,1,intra);
    for(int i=0;i<5;i++) send_unit(10,i);
    build(8,4,1,intra);
    for(int i=0;i<5;i++) send_unit(45,i);
    ms=wait_ms();
    printf("6 entire frames missing, next intact frame wait=%d ms\n",ms);
    CHECK(delivered==2);
#ifndef BASELINE
    CHECK(ms==4 && last_lost==6 && reports==1 && video.frames_lost_total==6);
#endif
    finish();

    begin();
    build(1,4,1,intra);
    for(int i=0;i<5;i++) send_unit(0,i);
    verify=0;
    build(3,4,1,two_refs);
    for(int i=0;i<5;i++) send_unit(5,i);
    printf("missing HEVC reference: substituted=%d refresh_requests=%d\n",substituted,requests);
#ifndef BASELINE
    CHECK(delivered==1 && !substituted && requests==1 && reports==1);
    for(int f=4;f<=6;f++) {
        build(f,4,1,prev);
        for(int i=0;i<5;i++) send_unit(5*(f-2),i);
    }
    CHECK(delivered==1 && requests==1 && reports==1);
    verify=1;
    build(7,4,1,back6);
    for(int i=0;i<5;i++) send_unit(25,i);
    CHECK(delivered==2 && last_lost==5 && video.frames_lost_total==5);
    puts("valid older reference accepted before IDR, no repeated reports OK");
#endif
    finish();

#ifndef BASELINE
    begin();
    build(1,6,1,intra);
    send_unit(65533,0); send_unit(65533,3); send_unit(65533,2);
    send_unit(65533,2); send_unit(65533,5);
    clock_us+=13000;
    takion_av_queues_flush_with_timeout(&transport);
    CHECK(!delivered && !reports);
    send_unit(65533,1); send_unit(65533,4);
    CHECK(delivered==1 && !reports);
    send_unit(65533,6);
    CHECK(transport.video_queue.begin==4);
    puts("13 ms reordering, duplicates and packet wrap OK");
    finish();

    begin();
    build(1,8,1,intra);
    for(int i=0;i<9;i++) if(i!=1 && i!=6) send_unit(8,i);
    CHECK(!delivered && wait_ms()==16 && reports==1);
    CHECK(video.frames_lost_total==1);
    build(2,8,1,intra);
    for(int i=0;i<9;i++) send_unit(17,i);
    CHECK(delivered==1 && !substituted && last_lost==1 && reports==1);
    puts("two irreparable holes share 16 ms, next clean frame accepted OK");
    finish();

    begin();
    build(65534,2,0,intra);
    send_unit(0,0); send_unit(0,1);
    build(1,2,0,intra);
    send_unit(2,0); send_unit(2,1);
    CHECK(delivered==2 && last_lost==2 && video.frames_lost_total==2 && reports==1);
    puts("whole-frame losses across frame counter wrap OK");
    finish();

    int tested=0;
    for(int k=2;k<40;k+=3) for(int a=0;a<k;a++) for(int b=a+1;b<k+2;b++) {
        begin();
        build(1,k,2,intra);
        for(int i=k+1;i>=0;i--) if(i!=a && i!=b) send_unit(65520,i);
        CHECK(delivered==1 && !reports && !wait_ms());
        ++tested;
        finish();
    }
    printf("%d reversed and double-loss recovery patterns OK\n",tested);
#endif
    return 0;
}
