// One fresh process per measurement. No input/output callbacks or devices.
#include "DrumDSP.h"
#include <mach/mach.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

static double footprint(void) {
    task_vm_info_data_t vm = {0};
    mach_msg_type_number_t size = TASK_VM_INFO_COUNT;
    if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&vm, &size) != KERN_SUCCESS) abort();
    return vm.phys_footprint / 1048576.0;
}

static uint64_t now(void) {
    return clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW);
}

int main(int argc, char **argv) {
    if (argc != 2) return 1;
    uint64_t metal = strtoull(argv[1], NULL, 10);
    if (!metal || metal >= (1u << 9)) return 1;
    // Resolve both measurement APIs before the first constructor. Keep the
    // footprint queries and all printing outside the timed regions.
    (void)now();
    (void)footprint();
    double initial = footprint();
    uint64_t start = now();
#ifdef ON_DEMAND
    CDKit *kit = cd_createEmpty();
    if (!kit || !cd_prepareSounds(kit, metal)) return 2;
#else
    CDKit *kit = cd_create();
    if (!kit) return 2;
#endif
    double first = (now() - start) / 1e6;
    double ready = footprint();
#ifdef ON_DEMAND
    enum { repeats = 10000 };
    start = now();
    for (int i = 0; i < repeats; ++i)
        if (!cd_prepareSounds(kit, metal)) return 2;
    double warm = (now() - start) / (double)repeats;
    double repeated = footprint();
    start = now();
    if (!cd_prepareSounds(kit, metal << 9)) return 2;
    double acoustic = (now() - start) / 1e6;
    double switched = footprint();
#endif
    cd_destroy(kit);
    printf("first_ms %.6f %.6f\n", first, ready - initial);
#ifdef ON_DEMAND
    printf("repeat_ns %.6f %.6f\n", warm, repeated - ready);
    printf("acoustic_ms %.6f %.6f\n", acoustic, switched - repeated);
#endif
}
