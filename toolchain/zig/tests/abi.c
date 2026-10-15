#include <stdint.h>

struct Point { double x, y; };
struct Rect { struct Point origin, size; };
struct Twelve { uint8_t bytes[12]; };

int check_c_twelve(struct Twelve value) {
    for (unsigned i = 0; i < 12; ++i)
        if (value.bytes[i] != i + 1) return 0;
    return 1;
}

struct Rect change_c_rect(struct Rect value) {
    value.origin.x += 1;
    value.origin.y += 2;
    value.size.x += 3;
    value.size.y += 4;
    return value;
}

#include <pthread.h>
int run_atomic_workers(void *(*worker)(void *)) {
    pthread_t threads[4];
    for (int i = 0; i < 4; ++i)
        if (pthread_create(&threads[i], NULL, worker, NULL)) return 1;
    for (int i = 0; i < 4; ++i)
        if (pthread_join(threads[i], NULL)) return 2;
    return 0;
}
