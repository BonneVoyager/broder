#include <stdbool.h>
#include <stddef.h>
#include <zlib.h>
size_t origami_blob_bound(size_t length) { return compressBound(length); }
bool origami_blob_compress(const unsigned char *input, size_t length, unsigned char *output, size_t *size) {
    z_stream stream = {0};
    if (deflateInit2(&stream, Z_DEFAULT_COMPRESSION, Z_DEFLATED, -MAX_WBITS, 8, Z_DEFAULT_STRATEGY) != Z_OK) return false;
    stream.next_in = (Bytef *)input; stream.avail_in = (uInt)length;
    stream.next_out = output; stream.avail_out = (uInt)*size;
    int status = deflate(&stream, Z_FINISH);
    *size = stream.total_out;
    deflateEnd(&stream);
    return status == Z_STREAM_END;
}
bool origami_blob_decompress(const unsigned char *input, size_t length, unsigned char *output, size_t capacity, size_t expected) {
    z_stream stream = {0};
    if (inflateInit2(&stream, -MAX_WBITS) != Z_OK) return false;
    stream.next_in = (Bytef *)input; stream.avail_in = (uInt)length;
    stream.next_out = output; stream.avail_out = (uInt)capacity;
    int status = inflate(&stream, Z_FINISH);
    bool valid = status == Z_STREAM_END && stream.total_out == expected && stream.avail_in == 0;
    inflateEnd(&stream);
    return valid;
}
