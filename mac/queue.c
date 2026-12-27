// The event queue between the Mac layer's threads and Blood's main loop.
#include "shim.h"
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

enum { MAX_WAITING = 4096 };

typedef struct Node {
    struct Node *next;
    RawEvent event;
    char text[];
} Node;

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static Node *head, *tail;
static uint32_t waiting;
static bool running, lost;
static uint64_t last_ticket;
static int wake[2] = {-1, -1};

// The pipe holds one byte exactly while the queue holds an event. Call with the lock held.
static void append(Node *node) {
    node->next = NULL;
    if (tail) {
        tail->next = node;
    } else {
        head = node;
        while (write(wake[1], "", 1) < 0 && errno == EINTR) {}
    }
    tail = node;
}

static size_t cut(const char *text, size_t max) {
    if (!text) return 0;
    size_t n = strnlen(text, max + 1);
    if (n <= max) return n;
    n = max;
    while (n > 0 && ((unsigned char)text[n] & 0xC0) == 0x80) n--;
    return n;
}

void shim_post(RawEvent event, const char *text0, const char *text1, const char *text2) {
    event.text0 = (uint32_t)cut(text0, TEXT_MAX / 4);
    event.text1 = (uint32_t)cut(text1, TEXT_MAX / 4);
    event.text2 = (uint32_t)cut(text2, TEXT_MAX / 2);
    Node *node = malloc(sizeof *node + event.text0 + event.text1 + event.text2);
    if (!node) abort();
    if (event.text0) memcpy(node->text, text0, event.text0);
    if (event.text1) memcpy(node->text + event.text0, text1, event.text1);
    if (event.text2) memcpy(node->text + event.text0 + event.text1, text2, event.text2);
    node->event = event;

    pthread_mutex_lock(&lock);
    bool full = waiting >= MAX_WAITING && event.kind != EventCode_Done;
    if (!running || (full && lost)) {
        free(node);
    } else {
        if (full) {
            // The first dropped event becomes the Lost marker, in the place where the gap is.
            node->event = (RawEvent){.kind = EventCode_Lost};
            lost = true;
        }
        waiting++;
        append(node);
    }
    pthread_mutex_unlock(&lock);
}

void shim_done(uint64_t ticket, OutcomeCode outcome) {
    shim_post((RawEvent){.kind = EventCode_Done, .id = ticket, .code = outcome}, NULL, NULL, NULL);
}

int32_t shim_start(void) {
    pthread_mutex_lock(&lock);
    if (running) {
        pthread_mutex_unlock(&lock);
        return -EBUSY;
    }
    if (pipe(wake) != 0) {
        int32_t failure = -errno;
        pthread_mutex_unlock(&lock);
        return failure;
    }
    for (int i = 0; i < 2; i++) {
        fcntl(wake[i], F_SETFD, FD_CLOEXEC);
        fcntl(wake[i], F_SETFL, O_NONBLOCK);
    }
    running = true;
    lost = false;
    last_ticket = 0;
    pthread_mutex_unlock(&lock);
    shim_platform_start();
    return wake[0];
}

int32_t shim_next(RawEvent *event, uint8_t *text, size_t text_cap) {
    pthread_mutex_lock(&lock);
    Node *node = head;
    if (node) {
        head = node->next;
        waiting--;
        if (node->event.kind == EventCode_Lost) lost = false;
        if (!head) {
            tail = NULL;
            char byte;
            while (read(wake[0], &byte, 1) < 0 && errno == EINTR) {}
        }
    }
    pthread_mutex_unlock(&lock);
    if (!node) return 0;
    size_t size = (size_t)node->event.text0 + node->event.text1 + node->event.text2;
    *event = node->event;
    memcpy(text, node->text, size < text_cap ? size : text_cap);
    free(node);
    return 1;
}

uint64_t shim_send(const RawCommand *command, const uint8_t *text, size_t text_len) {
    uint64_t ticket = ++last_ticket;
    char *copy = malloc(text_len + 1);
    if (!copy) abort();
    if (text_len) memcpy(copy, text, text_len);
    copy[text_len] = 0;
    shim_platform_send(ticket, *command, copy);
    free(copy);
    return ticket;
}

void shim_stop(void) {
    shim_platform_stop();
    pthread_mutex_lock(&lock);
    running = false;
    while (head) {
        Node *node = head;
        head = node->next;
        free(node);
    }
    tail = NULL;
    waiting = 0;
    close(wake[0]);
    close(wake[1]);
    wake[0] = wake[1] = -1;
    pthread_mutex_unlock(&lock);
}
