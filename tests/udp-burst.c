// SPDX-License-Identifier: LicenseRef-AGPL-3.0-only-OpenSSL
// Local WinSock microbenchmark. Only uses 127.0.0.1 and kernel-assigned ports.
#include "takion.c"
#include <stdlib.h>
#define CHECK(x) do { if(!(x)) {fprintf(stderr,"line %d: %s (%d)\n",__LINE__,#x,WSAGetLastError()); exit(1);} } while(0)
#ifdef BASELINE
#define takion_recv_stream(t,buf,n,timeout,budget) takion_recv(t,buf,n,timeout)
#endif
static int cmp(const void *p, const void *q) {
    uint64_t a=*(const uint64_t*)p, b=*(const uint64_t*)q;
    return (a>b)-(a<b);
}
int main(void)
{
    WSADATA wsa;
    CHECK(!WSAStartup(MAKEWORD(2,2),&wsa));
    ChiakiTakion t={0};
    CHECK(chiaki_stop_pipe_init(&t.stop_pipe)==CHIAKI_ERR_SUCCESS);
    t.sock=socket(AF_INET,SOCK_DGRAM,IPPROTO_UDP);
    SOCKET peer=socket(AF_INET,SOCK_DGRAM,IPPROTO_UDP);
    CHECK(t.sock!=INVALID_SOCKET && peer!=INVALID_SOCKET);
    t.a_rwnd=TAKION_A_RWND;
#ifndef BASELINE
    CHECK(!takion_set_receive_buffer(&t));
#else
    CHECK(!setsockopt(t.sock,SOL_SOCKET,SO_RCVBUF,(char *)&t.a_rwnd,sizeof(t.a_rwnd)));
#endif
    struct sockaddr_in local={0};
    local.sin_family=AF_INET;
    local.sin_addr.s_addr=htonl(INADDR_LOOPBACK);
    CHECK(!bind(t.sock,(struct sockaddr *)&local,sizeof(local)));
    int len=sizeof(local);
    CHECK(!getsockname(t.sock,(struct sockaddr *)&local,&len));
    CHECK(!connect(peer,(struct sockaddr *)&local,len));
    uint8_t bytes[1240]={0}, received[1500];
    unsigned left=0;
    enum { SAMPLES=250, COUNT=32 };
    uint64_t elapsed[SAMPLES];
    for(int r=-20;r<SAMPLES;r++)
    {
        for(int i=0;i<COUNT;i++)
        {
            bytes[0]=i;
            CHECK(send(peer,(char*)bytes,sizeof(bytes),0)==sizeof(bytes));
        }
        uint64_t start=chiaki_time_now_monotonic_us();
        for(int i=0;i<COUNT;i++)
        {
            size_t n=sizeof(received);
            CHECK(takion_recv_stream(&t,received,&n,500,&left)==CHIAKI_ERR_SUCCESS);
            CHECK(n==sizeof(bytes) && received[0]==i);
        }
        if(r>=0) elapsed[r]=chiaki_time_now_monotonic_us()-start;
    }
    qsort(elapsed,SAMPLES,sizeof(elapsed[0]),cmp);
    printf("localhost %d x %d ordered UDP packets (1240B) drain_us median=%llu p95=%llu\n",
           SAMPLES,COUNT,(unsigned long long)elapsed[SAMPLES/2],(unsigned long long)elapsed[SAMPLES*95/100]);
    size_t n=sizeof(received);
    CHECK(takion_recv_stream(&t,received,&n,2,&left)==CHIAKI_ERR_TIMEOUT);
    chiaki_stop_pipe_stop(&t.stop_pipe);
    CHECK(takion_recv_stream(&t,received,&n,100,&left)==CHIAKI_ERR_CANCELED);
    puts("Empty socket timeout and cancellation OK");
    closesocket(peer);
    closesocket(t.sock);
    chiaki_stop_pipe_fini(&t.stop_pipe);
    WSACleanup();
    return 0;
}
