#ifndef DICENEXT_POSIX_CRASH_LOG_H_
#define DICENEXT_POSIX_CRASH_LOG_H_

#include <fcntl.h>
#include <limits.h>
#include <signal.h>
#include <stdint.h>
#include <string.h>
#include <unistd.h>

static char dice_crash_log_path[PATH_MAX];

static void dice_write_crash_hex(int fd, uintptr_t value) {
  const char digits[] = "0123456789abcdef";
  char text[2 + 2 * sizeof(uintptr_t) + 1];
  text[0] = '0';
  text[1] = 'x';
  for (size_t i = sizeof(text) - 2; i >= 2; --i) {
    text[i] = digits[value & 15];
    value >>= 4;
  }
  text[sizeof(text) - 1] = '\n';
  (void)write(fd, text, sizeof(text));
}

static void dice_log_fatal_signal(int signo, siginfo_t* info, void* context) {
  (void)context;
  // Use only async-signal-safe operations. Return control to the default OS
  // handler by re-raising on the crashing thread (SA_RESETHAND).
  int fd = open(dice_crash_log_path,
                O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0600);
  if (fd >= 0) {
    const char signal_label[] = "Fatal native signal: ";
    const char code_label[] = "Signal code: ";
    const char address_label[] = "Fault address: ";
    (void)write(fd, signal_label, sizeof(signal_label) - 1);
    dice_write_crash_hex(fd, (uintptr_t)signo);
    if (info != NULL) {
      (void)write(fd, code_label, sizeof(code_label) - 1);
      dice_write_crash_hex(fd, (uintptr_t)info->si_code);
      if (info->si_code > 0 && signo != SIGABRT) {
        (void)write(fd, address_label, sizeof(address_label) - 1);
        dice_write_crash_hex(fd, (uintptr_t)info->si_addr);
      }
    }
    (void)close(fd);
  }
  (void)raise(signo);
}

static void dice_prepare_posix_crash_log(const char* path) {
  size_t length = strlen(path);
  if (length >= sizeof(dice_crash_log_path) || length == 0 ||
      dice_crash_log_path[0] != '\0') return;
  memcpy(dice_crash_log_path, path, length + 1);

  const int signals[] = {SIGABRT, SIGBUS, SIGFPE, SIGILL, SIGSEGV, SIGTRAP};
  struct sigaction handler;
  memset(&handler, 0, sizeof(handler));
  handler.sa_sigaction = dice_log_fatal_signal;
  handler.sa_flags = SA_SIGINFO | SA_RESETHAND | SA_ONSTACK;
  sigemptyset(&handler.sa_mask);
  for (size_t i = 0; i < sizeof(signals) / sizeof(signals[0]); ++i) {
    struct sigaction previous;
    if (sigaction(signals[i], NULL, &previous) == 0 &&
        previous.sa_handler == SIG_DFL) {
      (void)sigaction(signals[i], &handler, NULL);
    }
  }
}

#endif  // DICENEXT_POSIX_CRASH_LOG_H_
