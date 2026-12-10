#include "CrashLog.h"
#include "../../native/posix_crash_log.h"

void dice_install_crash_log(const char* path) {
  dice_prepare_posix_crash_log(path);
}
