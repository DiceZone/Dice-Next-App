#include "my_application.h"
#include "../../native/posix_crash_log.h"

int main(int argc, char** argv) {
  g_autofree gchar* log_dir =
      g_build_filename(g_get_user_data_dir(), APPLICATION_ID, "error-logs", nullptr);
  if (g_mkdir_with_parents(log_dir, 0700) == 0) {
    g_autofree gchar* log_name = g_strdup_printf(
        "native-linux-%" G_GINT64_FORMAT "-%d.log", g_get_real_time() / 1000,
        static_cast<int>(getpid()));
    g_autofree gchar* log_path = g_build_filename(log_dir, log_name, nullptr);
    dice_prepare_posix_crash_log(log_path);
  }
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
