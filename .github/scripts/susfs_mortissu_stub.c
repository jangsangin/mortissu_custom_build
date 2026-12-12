// SPDX-License-Identifier: GPL-2.0
// See susfs_mortissu_stub.h for why these exist and what they deliberately do
// NOT do.
#include <linux/jump_label.h>
#include <linux/fs.h>
#include <linux/printk.h>
#include "susfs_mortissu_stub.h"

// fs/exec.c declares this as `extern struct static_key_true ksu_su_compat_enabled;`
// and reads it with static_branch_likely(). The type has to match that
// declaration, so this is a static_key_true initialised in its FALSE state
// (STATIC_KEY_INIT_FALSE is the same inner initialiser DEFINE_STATIC_KEY_FALSE
// uses; only the outer wrapper name picked by upstream differs) rather than
// DEFINE_STATIC_KEY_TRUE(), which would start it true. Nothing in this file
// ever flips it, so the whole inline su-hiding block it guards never runs;
// MortisSU's own su-hiding is the only one in effect.
struct static_key_true ksu_su_compat_enabled = { .key = STATIC_KEY_INIT_FALSE };

int ksu_handle_execveat(int *fd, struct filename **filename_ptr, void *argv,
			void *envp, int *flags)
{
	return -EINVAL;
}

int ksu_handle_execveat_sucompat(int *fd, struct filename **filename_ptr,
				  void *argv, void *envp, int *flags)
{
	return -EINVAL;
}

int ksu_handle_post_execveat_sucompat(int *fd, struct filename **filename_ptr,
				       void *argv, void *envp, int *flags,
				       int *retval)
{
	return 0;
}

int ksu_handle_faccessat(int *dfd, struct filename **filename, int *mode,
			  int *__unused_flags)
{
	return 0;
}

int ksu_handle_stat(int *dfd, struct filename **filename, int *flags)
{
	return 0;
}

// drivers/input/input.c: guarded the same way with a static key of the same type.
struct static_key_true ksu_is_input_hook_enabled = { .key = STATIC_KEY_INIT_FALSE };

int ksu_handle_input_handle_event(unsigned int *type, unsigned int *code,
				   int *value)
{
	return 0;
}
