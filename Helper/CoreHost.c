// Unprivileged parent for the app's own Mihomo. Keep the child unreaped until
// shutdown is complete, so its PID cannot be reassigned to another program.
#include <errno.h>
#include <stdint.h>
#include <signal.h>
#include <stdlib.h>
#include <sys/event.h>
#include <sys/wait.h>
#include <unistd.h>

static int stop_child(pid_t child) {
    kill(child, SIGTERM);
    for (int i = 0; i < 40; ++i) {
        pid_t result = waitpid(child, NULL, WNOHANG);
        if (result == child || (result < 0 && errno == ECHILD)) return 0;
        usleep(50000);
    }
    kill(child, SIGKILL);
    while (waitpid(child, NULL, 0) < 0 && errno == EINTR) {}
    return 0;
}

int main(int argc, char **argv) {
    if (argc < 3) return 1;
    pid_t parent = getppid();
    if (parent <= 1 || parent != atoi(argv[1])) return 1;

    int queue = kqueue();
    if (queue < 0) return 1;
    struct kevent events[3], event;
    signal(SIGTERM, SIG_IGN);
    signal(SIGINT, SIG_IGN);
    EV_SET(&events[0], parent, EVFILT_PROC, EV_ADD, NOTE_EXIT, 0, NULL);
    EV_SET(&events[1], SIGTERM, EVFILT_SIGNAL, EV_ADD, 0, 0, NULL);
    EV_SET(&events[2], SIGINT, EVFILT_SIGNAL, EV_ADD, 0, 0, NULL);
    if (kevent(queue, events, 3, NULL, 0, NULL) < 0 || getppid() != parent) return 1;

    pid_t child = fork();
    if (child < 0) return 1;
    if (child == 0) {
        close(queue);
        signal(SIGTERM, SIG_DFL);
        signal(SIGINT, SIG_DFL);
        execv(argv[2], argv + 2);
        _exit(127);
    }
    EV_SET(&events[0], child, EVFILT_PROC, EV_ADD, NOTE_EXIT, 0, NULL);
    if (kevent(queue, events, 1, NULL, 0, NULL) < 0) return stop_child(child);
    int n;
    do { n = kevent(queue, NULL, 0, &event, 1, NULL); } while (n < 0 && errno == EINTR);
    if (n == 1 && event.filter == EVFILT_PROC && event.ident == (uintptr_t)child) {
        int status;
        if (waitpid(child, &status, 0) == child && WIFEXITED(status)) return WEXITSTATUS(status);
        return 1;
    }
    return stop_child(child);
}
