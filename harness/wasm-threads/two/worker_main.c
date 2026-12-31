/* worker_main.c -- entry points for a Miser VM that lives in a web worker.
 *
 * Replaces src/vm/main.c in the link (the Miser checkout is not edited).
 * main.c loads a world, calls its initial function once and exits. A worker
 * needs the world to stay loaded between messages, so the two steps are
 * split and exported to JavaScript:
 *
 *   miser_boot(path)  load the world at PATH (a file in Emscripten's
 *                     in-memory file system) and set up the main thread.
 *   miser_run()       call the world's initial function (its toplevel) and
 *                     return when it returns. The heap is kept, so Lisp
 *                     globals survive from one call to the next.
 *
 * Uses only what src/vm/miser.h declares and main.c itself calls.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <emscripten.h>

#include "miser.h"

#define DEFAULT_STACK_BYTES ((size_t)16 * 1024 * 1024)

static struct thread main_thread;
static char *boot_argv[3];

EMSCRIPTEN_KEEPALIVE
int miser_boot(const char *world)
{
    const char *problem = os_check_platform();
    char *path;
    long file;
    size_t stack_bytes;

    if (problem) {
        fprintf(stderr, "miser: %s\n", problem);
        return 1;
    }
    boot_argv[0] = "miser";
    path = image_world_name(world);
    boot_argv[1] = image_world_name(world); /* kept for the VM's command line */
    boot_argv[2] = 0;
    file = path ? os_open(path, MISER_OPEN_INPUT) : -1;
    if (file < 0) {
        char why[256];

        os_error_message(file, why, sizeof why);
        fprintf(stderr, "miser: %s: %s\n", path ? path : world, why);
        return 1;
    }
    vm_init();
    vm.argc = 2;
    vm.argv = boot_argv;
    vm.first_argument = 2;
    if (image_load(file, path, 0) != 0) {
        return 1;
    }
    free(path);
    stack_bytes = vm.image.control_stack_bytes ? vm.image.control_stack_bytes : DEFAULT_STACK_BYTES;
    if (thread_init(&main_thread, stack_bytes) != 0) {
        fputs("miser: cannot reserve the stacks\n", stderr);
        return 1;
    }
    return 0;
}

/* VM_RETURNED (-1) when the toplevel returned, else the exit status. */
EMSCRIPTEN_KEEPALIVE
int miser_run(void)
{
    return vm_call(&main_thread, vm.roots[MISER_ROOT_INITIAL_FUNCTION], 0, 0);
}

int main(void)
{
    return 0; /* The worker calls miser_boot and miser_run. */
}
