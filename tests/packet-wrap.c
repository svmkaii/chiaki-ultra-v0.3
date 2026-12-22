#include <chiaki/packetstats.h>
#include <stdio.h>
#include <inttypes.h>

int main(void)
{
    ChiakiPacketStats stats;
    if (chiaki_packet_stats_init(&stats) != CHIAKI_ERR_SUCCESS)
        return 2;
    unsigned windows = 0, spikes = 0;
    for (unsigned i = 1; i <= 200000; ++i) {
        chiaki_packet_stats_push_seq(&stats, (ChiakiSeqNum16)i);
        if (i % 20 != 0) continue;
        uint64_t received, lost;
        chiaki_packet_stats_push_generation(&stats, 300, 0);
        chiaki_packet_stats_get(&stats, true, &received, &lost);
        ++windows;
        if (lost || received != 320) {
            double loss = (double)lost / (lost + received);
            printf("t=%.2f s received=%" PRIu64 " lost=%" PRIu64 " measured=%.1f%%\n", i / 100., received, lost, loss * 100.);
            ++spikes;
        }
    }
    printf("%u windows, %u false spikes\n", windows, spikes);
    chiaki_packet_stats_fini(&stats);
    return spikes != 0;
}
