// Debian nginx uses pwritev64 for buffered request bodies and responses.
// Grain files support positioned writes one buffer at a time.
#define _FILE_OFFSET_BITS 64
#define _DEFAULT_SOURCE
#include <errno.h>
#include <sys/uio.h>
#include <unistd.h>

ssize_t pwritev(int fd, const struct iovec *buffers, int count, off_t offset) {
    ssize_t total = 0;
    for (int i = 0; i < count; ++i) {
        const char *data = buffers[i].iov_base;
        size_t remaining = buffers[i].iov_len;
        while (remaining > 0) {
            ssize_t written = pwrite(fd, data, remaining, offset);
            if (written < 0 && errno == EINTR) continue;
            if (written < 0) return total ? total : -1;
            if (written == 0) return total;
            data += written;
            remaining -= written;
            offset += written;
            total += written;
        }
    }
    return total;
}
