#import "extension_package.h"
#import <Security/Security.h>
#import <CommonCrypto/CommonDigest.h>
#import <CoreFoundation/CoreFoundation.h>
#import <zlib.h>
#import <sys/stat.h>
#import <fcntl.h>
#import <unistd.h>

// CRX3 wire format and algorithms follow Chromium components/crx_file/crx3.proto
// and crx_verifier.cc. The implementation checks the developer identity AND the
// pinned production Web Store publisher proof before preparing a downloaded CRX.
static const NSUInteger BRMaxPackage = 64 * 1024 * 1024;
static const NSUInteger BRMaxHeader = 1024 * 1024;
static const NSUInteger BRMaxExpanded = 256 * 1024 * 1024;
static const NSUInteger BRMaxFile = 32 * 1024 * 1024;
static const NSUInteger BRMaxEntries = 8192;
static NSString *const BRErrorDomain = @"BroderExtensionPackage";

static BOOL BRFail(NSError **error, NSString *message) {
    if (error) *error = [NSError errorWithDomain:BRErrorDomain code:1 userInfo:@{NSLocalizedDescriptionKey:message}];
    return NO;
}
static BOOL BRString(id value, NSUInteger maximum) {
    return [value isKindOfClass:NSString.class] && [value length] > 0 && [value lengthOfBytesUsingEncoding:NSUTF8StringEncoding] <= maximum &&
        [value rangeOfString:[NSString stringWithCharacters:(unichar[]){0} length:1]].location == NSNotFound;
}
static BOOL BRID(NSString *value) {
    if (!BRString(value, 32) || value.length != 32) return NO;
    for (NSUInteger i = 0; i < 32; i++) if ([value characterAtIndex:i] < 'a' || [value characterAtIndex:i] > 'p') return NO;
    return YES;
}
NSString *BRChromeWebStoreID(NSString *source) {
    if (!BRString(source, 8192)) return nil;
    if (BRID(source)) return [source copy];
    NSURLComponents *url = [NSURLComponents componentsWithString:source];
    if (![url.scheme isEqual:@"https"] || url.user || url.password || url.fragment || (url.port && url.port.integerValue != 443)) return nil;
    NSArray<NSString *> *parts = [url.percentEncodedPath componentsSeparatedByString:@"/"];
    NSString *slug, *identifier;
    if ([url.host isEqual:@"chromewebstore.google.com"] && parts.count == 4 && [parts[1] isEqual:@"detail"]) {
        slug = parts[2]; identifier = parts[3];
    } else if ([url.host isEqual:@"chrome.google.com"] && parts.count == 5 && [parts[1] isEqual:@"webstore"] && [parts[2] isEqual:@"detail"]) {
        slug = parts[3]; identifier = parts[4];
    } else return nil;
    // The display-name segment is not an identity: CWS uses Unicode names such
    // as mymind's em dash. Decode that one segment once, after splitting the
    // encoded path, while keeping the host, path shape and raw ID strict.
    slug = [slug stringByRemovingPercentEncoding];
    if (!BRID(identifier) || !slug.length || [slug isEqual:@"."] || [slug isEqual:@".."]) return nil;
    NSCharacterSet *slugCharacters = [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._"];
    NSMutableCharacterSet *forbidden = [NSCharacterSet.controlCharacterSet mutableCopy];
    [forbidden formUnionWithCharacterSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    [forbidden formUnionWithCharacterSet:NSCharacterSet.illegalCharacterSet];
    if ([slug rangeOfCharacterFromSet:forbidden].location != NSNotFound) return nil;
    for (NSUInteger i=0; i<slug.length; i++) {
        unichar character=[slug characterAtIndex:i];
        // Reject decoded separators, delimiters and percent signs, including
        // double-encoded paths; non-ASCII display text never enters a path/URL.
        if (character<128 && ![slugCharacters characterIsMember:character]) return nil;
    }
    return identifier;
}
static uint16_t BR16(const uint8_t *p) { return (uint16_t)p[0] | (uint16_t)p[1] << 8; }
static uint32_t BR32(const uint8_t *p) { return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24; }
static NSString *BRHex(const uint8_t *bytes, NSUInteger length) {
    char text[length * 2 + 1];
    for (NSUInteger i = 0; i < length; i++) { text[2*i] = "0123456789abcdef"[bytes[i] >> 4]; text[2*i+1] = "0123456789abcdef"[bytes[i] & 15]; }
    text[length*2] = 0;
    return [NSString stringWithUTF8String:text];
}
static NSString *BRKeyID(NSData *key) {
    uint8_t hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(key.bytes, (CC_LONG)key.length, hash);
    char result[33];
    for (NSUInteger i = 0; i < 16; i++) { result[i*2] = 'a' + (hash[i] >> 4); result[i*2+1] = 'a' + (hash[i] & 15); }
    result[32] = 0;
    return [NSString stringWithUTF8String:result];
}

// A bounded protobuf reader: reject duplicate singular fields, oversized
// varints and unsupported wire types instead of accepting ambiguous headers.
typedef struct { const uint8_t *bytes; NSUInteger length, offset; } BRReader;
static BOOL BRVarint(BRReader *r, uint64_t *value) {
    *value = 0;
    for (unsigned i = 0; i < 10; i++) {
        if (r->offset == r->length) return NO;
        uint8_t b = r->bytes[r->offset++];
        if (i == 9 && b > 1) return NO;
        *value |= (uint64_t)(b & 127) << (7 * i);
        if (!(b & 128)) return YES;
    }
    return NO;
}
static BOOL BRField(BRReader *r, uint64_t *tag, NSData **data) {
    if (!BRVarint(r, tag) || !(*tag >> 3) || (*tag >> 3) > 0x1fffffff) return NO;
    uint64_t n;
    switch (*tag & 7) {
        case 0: return BRVarint(r, &n);
        case 1: if (r->length - r->offset < 8) return NO; r->offset += 8; return YES;
        case 5: if (r->length - r->offset < 4) return NO; r->offset += 4; return YES;
        case 2:
            if (!BRVarint(r, &n) || n > r->length - r->offset) return NO;
            *data = [NSData dataWithBytes:r->bytes + r->offset length:(NSUInteger)n];
            r->offset += (NSUInteger)n;
            return YES;
        default: return NO;
    }
}
static NSDictionary *BRProof(NSData *encoded, NSUInteger algorithm) {
    BRReader r = {encoded.bytes, encoded.length, 0};
    NSData *key, *signature;
    while (r.offset < r.length) {
        uint64_t tag; NSData *data = nil;
        if (!BRField(&r, &tag, &data)) return nil;
        if ((tag >> 3) == 1) { if (key || !data) return nil; key = data; }
        if ((tag >> 3) == 2) { if (signature || !data) return nil; signature = data; }
    }
    if (!key.length || key.length > 8192 || !signature.length || signature.length > 8192) return nil;
    return @{@"key":key, @"signature":signature, @"algorithm":@(algorithm)};
}

// Strict DER SPKI extraction. Security expects PKCS#1 RSA public keys or X9.63
// EC points, rather than an unparsed SPKI container.
static BOOL BRDER(BRReader *r, uint8_t tag, BRReader *content) {
    if (r->length - r->offset < 2 || r->bytes[r->offset++] != tag) return NO;
    uint8_t first = r->bytes[r->offset++];
    NSUInteger length = first;
    if (first & 128) {
        unsigned count = first & 127;
        if (!count || count > 4 || count > r->length - r->offset || r->bytes[r->offset] == 0) return NO;
        length = 0;
        for (unsigned i = 0; i < count; i++) length = (length << 8) | r->bytes[r->offset++];
        if (length < 128) return NO;
    }
    if (length > r->length - r->offset) return NO;
    *content = (BRReader){r->bytes + r->offset, length, 0};
    r->offset += length;
    return YES;
}
static SecKeyRef BRPublicKey(NSData *data, BOOL rsa) CF_RETURNS_RETAINED {
    static const uint8_t rsaOID[] = {0x06,0x09,0x2a,0x86,0x48,0x86,0xf7,0x0d,0x01,0x01,0x01,0x05,0x00};
    static const uint8_t ecOID[] = {0x06,0x07,0x2a,0x86,0x48,0xce,0x3d,0x02,0x01,0x06,0x08,0x2a,0x86,0x48,0xce,0x3d,0x03,0x01,0x07};
    BRReader all = {data.bytes, data.length, 0}, sequence, algorithm, bits;
    if (!BRDER(&all, 0x30, &sequence) || all.offset != all.length ||
        !BRDER(&sequence, 0x30, &algorithm) || !BRDER(&sequence, 0x03, &bits) || sequence.offset != sequence.length ||
        !bits.length || bits.bytes[0] != 0) return NULL;
    const uint8_t *oid = rsa ? rsaOID : ecOID;
    NSUInteger oidLength = rsa ? sizeof(rsaOID) : sizeof(ecOID);
    if (algorithm.length != oidLength || memcmp(algorithm.bytes, oid, oidLength)) return NULL;
    if (!rsa && (bits.length != 66 || bits.bytes[1] != 4)) return NULL;
    NSData *raw = [NSData dataWithBytes:bits.bytes + 1 length:bits.length - 1];
    NSDictionary *attributes = @{(__bridge id)kSecAttrKeyType:(__bridge id)(rsa ? kSecAttrKeyTypeRSA : kSecAttrKeyTypeECSECPrimeRandom), (__bridge id)kSecAttrKeyClass:(__bridge id)kSecAttrKeyClassPublic};
    SecKeyRef key = SecKeyCreateWithData((__bridge CFDataRef)raw, (__bridge CFDictionaryRef)attributes, NULL);
    if (key && rsa) {
        NSDictionary *info = CFBridgingRelease(SecKeyCopyAttributes(key));
        NSUInteger size = [info[(__bridge id)kSecAttrKeySizeInBits] unsignedIntegerValue];
        if (size < 2048 || size > 8192) { CFRelease(key); return NULL; }
    }
    return key;
}
static NSData *BRVerifyCRX(NSData *data, NSString *expected, BOOL requirePublisher, BOOL *publisherVerified, NSError **error) {
    const uint8_t *bytes = data.bytes;
    if (data.length < 12 || data.length > BRMaxPackage || memcmp(bytes, "Cr24", 4) || BR32(bytes + 4) != 3)
        { BRFail(error, @"A bounded, signed CRX3 package is required."); return nil; }
    NSUInteger headerLength = BR32(bytes + 8);
    if (!headerLength || headerLength > BRMaxHeader || headerLength > data.length - 12)
        { BRFail(error, @"Invalid CRX3 header length."); return nil; }
    BRReader header = {bytes + 12, headerLength, 0};
    NSData *signedHeader = nil;
    NSMutableArray *proofs = [NSMutableArray new];
    while (header.offset < header.length) {
        uint64_t tag; NSData *field = nil;
        if (!BRField(&header, &tag, &field)) { BRFail(error, @"Malformed CRX3 protobuf header."); return nil; }
        if ((tag >> 3) == 2 || (tag >> 3) == 3) {
            NSDictionary *proof = field ? BRProof(field, tag >> 3) : nil;
            if (!proof || proofs.count >= 16) { BRFail(error, @"Invalid or excessive CRX3 signature proofs."); return nil; }
            [proofs addObject:proof];
        } else if ((tag >> 3) == 10000) {
            if (signedHeader || !field.length) { BRFail(error, @"Missing or duplicate CRX3 signed header."); return nil; }
            signedHeader = field;
        }
    }
    if (!signedHeader || !proofs.count) { BRFail(error, @"Unsigned extension package."); return nil; }
    BRReader signedReader = {signedHeader.bytes, signedHeader.length, 0};
    NSData *identifier = nil;
    while (signedReader.offset < signedReader.length) {
        uint64_t tag; NSData *field = nil;
        if (!BRField(&signedReader, &tag, &field)) { BRFail(error, @"Invalid CRX3 signed data."); return nil; }
        if ((tag >> 3) == 1) { if (identifier || field.length != 16) { BRFail(error, @"Invalid CRX3 identity."); return nil; } identifier = field; }
    }
    if (identifier.length != 16) { BRFail(error, @"Missing CRX3 identity."); return nil; }
    char idText[33];
    const uint8_t *idBytes = identifier.bytes;
    for (NSUInteger i = 0; i < 16; i++) { idText[i*2] = 'a' + (idBytes[i] >> 4); idText[i*2+1] = 'a' + (idBytes[i] & 15); }
    idText[32] = 0;
    if (![expected isEqual:[NSString stringWithUTF8String:idText]]) { BRFail(error, @"The signed package does not match this store listing."); return nil; }
    const uint8_t publisherHash[32] = {0x61,0xf7,0xf2,0xa6,0xbf,0xcf,0x74,0xcd,0x0b,0xc1,0xfe,0x24,0x97,0xcc,0x9b,0x04,0x25,0x4c,0x65,0x8f,0x79,0xf2,0x14,0x53,0x92,0x86,0x7e,0xa8,0x36,0x63,0x67,0xcf};
    NSUInteger payloadOffset = 12 + headerLength;
    NSData *archive = [data subdataWithRange:NSMakeRange(payloadOffset, data.length - payloadOffset)];
    CC_SHA256_CTX digest;
    CC_SHA256_Init(&digest);
    static const char prefix[] = "CRX3 SignedData";
    CC_SHA256_Update(&digest, prefix, sizeof(prefix)); // Includes the NUL byte.
    uint32_t size = (uint32_t)signedHeader.length;
    uint8_t littleSize[4] = {(uint8_t)size,(uint8_t)(size>>8),(uint8_t)(size>>16),(uint8_t)(size>>24)};
    CC_SHA256_Update(&digest, littleSize, 4);
    CC_SHA256_Update(&digest, signedHeader.bytes, (CC_LONG)signedHeader.length);
    CC_SHA256_Update(&digest, archive.bytes, (CC_LONG)archive.length);
    uint8_t hash[32]; CC_SHA256_Final(hash, &digest);
    NSData *hashData = [NSData dataWithBytes:hash length:32];
    BOOL developer = NO, publisher = NO;
    for (NSDictionary *proof in proofs) {
        NSData *keyData = proof[@"key"];
        BOOL rsa = [proof[@"algorithm"] integerValue] == 2;
        SecKeyRef key = BRPublicKey(keyData, rsa);
        SecKeyAlgorithm algorithm = rsa ? kSecKeyAlgorithmRSASignatureDigestPKCS1v15SHA256 : kSecKeyAlgorithmECDSASignatureDigestX962SHA256;
        BOOL verified = key && SecKeyVerifySignature(key, algorithm, (__bridge CFDataRef)hashData, (__bridge CFDataRef)proof[@"signature"], NULL);
        if (key) CFRelease(key);
        if (!verified) { BRFail(error, @"An extension signature is invalid."); return nil; }
        developer |= [BRKeyID(keyData) isEqual:expected];
        uint8_t keyHash[32]; CC_SHA256(keyData.bytes, (CC_LONG)keyData.length, keyHash);
        publisher |= memcmp(keyHash, publisherHash, 32) == 0;
    }
    if (!developer || (requirePublisher && !publisher)) { BRFail(error, @"The package lacks the required developer or Chrome Web Store publisher signature."); return nil; }
    *publisherVerified = publisher;
    return archive;
}

@interface BRZipEntry : NSObject
@property NSString *path;
@property NSData *name;
@property NSUInteger offset, dataOffset, endOffset, compressed, expanded;
@property uint16_t method, flags;
@property uint32_t crc;
@property BOOL directory;
@end
@implementation BRZipEntry
@end

static BOOL BRRelativePath(NSString *path, BOOL directory) {
    if (!BRString(path, 1024) || [path hasPrefix:@"/"] || [path containsString:@"\\"] || [path containsString:@":"]) return NO;
    NSString *canonical = directory && [path hasSuffix:@"/"] ? [path substringToIndex:path.length - 1] : path;
    if (!canonical.length || (!directory && [path hasSuffix:@"/"])) return NO;
    for (NSString *component in [canonical componentsSeparatedByString:@"/"]) {
        if (!component.length || [component isEqual:@"."] || [component isEqual:@".."] ||
            [component lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 255) return NO;
    }
    return YES;
}
static NSArray<BRZipEntry *> *BRZipIndex(NSData *archive, NSError **error) {
    const uint8_t *b = archive.bytes;
    NSUInteger length = archive.length;
    if (length < 22) { BRFail(error, @"Truncated ZIP archive."); return nil; }
    NSUInteger end = NSNotFound, lower = length > 65557 ? length - 65557 : 0;
    for (NSUInteger candidate = length - 22;; candidate--) {
        if (BR32(b + candidate) == 0x06054b50 && BR16(b + candidate + 20) == length - candidate - 22) { end = candidate; break; }
        if (candidate == lower) break;
    }
    if (end == NSNotFound || BR16(b+end+4) || BR16(b+end+6) || BR16(b+end+8) != BR16(b+end+10))
        { BRFail(error, @"Split or malformed ZIP archives are not supported."); return nil; }
    NSUInteger count = BR16(b+end+10), centralSize = BR32(b+end+12), central = BR32(b+end+16);
    if (!count || count > BRMaxEntries || central > end || centralSize != end - central)
        { BRFail(error, @"ZIP directory bounds or entry count are invalid."); return nil; }
    NSMutableArray<BRZipEntry *> *entries = [NSMutableArray new];
    NSMutableSet *names = [NSMutableSet new];
    NSUInteger cursor = central, expandedTotal = 0;
    for (NSUInteger i = 0; i < count; i++) {
        if (cursor > end || end - cursor < 46 || BR32(b+cursor) != 0x02014b50)
            { BRFail(error, @"Malformed ZIP directory entry."); return nil; }
        uint16_t flags = BR16(b+cursor+8), method = BR16(b+cursor+10);
        NSUInteger compressed = BR32(b+cursor+20), expanded = BR32(b+cursor+24);
        NSUInteger nameLength = BR16(b+cursor+28), extraLength = BR16(b+cursor+30), commentLength = BR16(b+cursor+32);
        uint32_t external = BR32(b+cursor+38);
        NSUInteger offset = BR32(b+cursor+42);
        if ((flags & ~(0x0006 | 0x0008 | 0x0800)) || (method != 0 && method != 8) || BR16(b+cursor+34) ||
            nameLength == 0 || nameLength > 1024 || nameLength + extraLength + commentLength > end - cursor - 46 ||
            compressed > BRMaxPackage || expanded > BRMaxFile || expanded > MAX(1024 * 1024, compressed * 200) ||
            expanded > BRMaxExpanded - expandedTotal || offset > central || central - offset < 30)
            { BRFail(error, @"ZIP encryption, compression, size or resource limits are unsupported."); return nil; }
        expandedTotal += expanded;
        NSData *name = [NSData dataWithBytes:b+cursor+46 length:nameLength];
        if (!(flags & 0x0800)) for (NSUInteger k = 0; k < nameLength; k++) if (((const uint8_t *)name.bytes)[k] > 127)
            { BRFail(error, @"Non-UTF-8 ZIP names are unsupported."); return nil; }
        NSString *path = [[NSString alloc] initWithData:name encoding:NSUTF8StringEncoding];
        BOOL directory = [path hasSuffix:@"/"];
        uint16_t mode = external >> 16;
        if (!BRRelativePath(path, directory) || ((mode & S_IFMT) && (mode & S_IFMT) != S_IFREG && (mode & S_IFMT) != S_IFDIR) ||
            ((mode & S_IFMT) == S_IFDIR && !directory) || ((mode & S_IFMT) == S_IFREG && directory) ||
            ((external & 0x10) && !directory) || (directory && expanded != 0))
            { BRFail(error, @"ZIP contains an unsafe path, symlink or special file."); return nil; }
        NSString *key = [[directory ? [path substringToIndex:path.length-1] : path precomposedStringWithCanonicalMapping] lowercaseString];
        if ([names containsObject:key]) { BRFail(error, @"ZIP contains duplicate or colliding paths."); return nil; }
        [names addObject:key];
        if (BR32(b+offset) != 0x04034b50 || BR16(b+offset+6) != flags || BR16(b+offset+8) != method || BR16(b+offset+26) != nameLength)
            { BRFail(error, @"ZIP local and central headers disagree."); return nil; }
        NSUInteger localExtra = BR16(b+offset+28);
        if (nameLength + localExtra > central - offset - 30 || memcmp(b+offset+30, name.bytes, nameLength))
            { BRFail(error, @"ZIP local path bounds are invalid."); return nil; }
        NSUInteger dataOffset = offset + 30 + nameLength + localExtra;
        if (compressed > central - dataOffset) { BRFail(error, @"ZIP payload overlaps its directory."); return nil; }
        uint32_t crc = BR32(b+cursor+16);
        NSUInteger dataEnd = dataOffset + compressed;
        if (flags & 8) {
            if (central - dataEnd >= 4 && BR32(b+dataEnd) == 0x08074b50) dataEnd += 4;
            if (central - dataEnd < 12 || BR32(b+dataEnd) != crc || BR32(b+dataEnd+4) != compressed || BR32(b+dataEnd+8) != expanded)
                { BRFail(error, @"ZIP data descriptor is invalid."); return nil; }
            dataEnd += 12;
        } else if (BR32(b+offset+14) != crc || BR32(b+offset+18) != compressed || BR32(b+offset+22) != expanded)
            { BRFail(error, @"ZIP local sizes or checksum disagree."); return nil; }
        if (method == 0 && compressed != expanded) { BRFail(error, @"Stored ZIP entry has inconsistent sizes."); return nil; }
        BRZipEntry *entry = [BRZipEntry new];
        entry.path = directory ? [path substringToIndex:path.length-1] : path;
        entry.name = name; entry.offset = offset; entry.dataOffset = dataOffset; entry.endOffset = dataEnd;
        entry.compressed = compressed; entry.expanded = expanded; entry.method = method; entry.flags = flags;
        entry.crc = crc; entry.directory = directory;
        [entries addObject:entry];
        cursor += 46 + nameLength + extraLength + commentLength;
    }
    if (cursor != end) { BRFail(error, @"ZIP directory length is inconsistent."); return nil; }
    NSArray<BRZipEntry *> *ordered = [entries sortedArrayUsingComparator:^NSComparisonResult(BRZipEntry *a, BRZipEntry *b) {
        return a.offset < b.offset ? NSOrderedAscending : a.offset > b.offset ? NSOrderedDescending : NSOrderedSame;
    }];
    NSUInteger next = 0;
    for (BRZipEntry *entry in ordered) {
        if (entry.offset != next) { BRFail(error, @"Overlapping ZIP entries or unrecognized ZIP records."); return nil; }
        next = entry.endOffset;
    }
    if (next != central) { BRFail(error, @"ZIP payload bounds are inconsistent."); return nil; }
    return entries;
}
static BOOL BRWrite(int fd, const uint8_t *data, NSUInteger length) {
    while (length) {
        ssize_t written = write(fd, data, length);
        if (written < 0 && errno == EINTR) continue;
        if (written <= 0) return NO;
        data += written; length -= (NSUInteger)written;
    }
    return YES;
}
// Open every ancestor relative to a directory descriptor without following links.
// The stage root starts empty, and only regular files/directories are created.
static int BRParent(int root, NSArray<NSString *> *components) {
    int parent = dup(root);
    for (NSUInteger i = 0; parent >= 0 && i + 1 < components.count; i++) {
        const char *part = components[i].fileSystemRepresentation;
        if (mkdirat(parent, part, 0700) && errno != EEXIST) { close(parent); return -1; }
        int next = openat(parent, part, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
        close(parent); parent = next;
    }
    return parent;
}
static BOOL BRExtractEntry(int root, NSData *archive, BRZipEntry *entry, NSProgress *progress, NSError **error) {
    NSArray<NSString *> *parts = [entry.path componentsSeparatedByString:@"/"];
    int parent = BRParent(root, parts);
    if (parent < 0) return BRFail(error, @"Cannot create a safe extraction directory.");
    const char *last = parts.lastObject.fileSystemRepresentation;
    int output = -1;
    if (entry.directory) {
        if (mkdirat(parent, last, 0700) && errno != EEXIST) { close(parent); return BRFail(error, @"Cannot create extension directory."); }
        output = openat(parent, last, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    } else output = openat(parent, last, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600);
    close(parent);
    if (output < 0) return BRFail(error, @"Extension archive path collides or cannot be created.");
    const uint8_t *input = (const uint8_t *)archive.bytes + entry.dataOffset;
    NSUInteger produced = 0;
    uLong crc = crc32(0, Z_NULL, 0);
    BOOL valid = YES;
    if (entry.method == 0) {
        for (NSUInteger offset = 0; offset < entry.expanded && valid;) {
            NSUInteger count = MIN((NSUInteger)65536, entry.expanded-offset);
            if (progress.cancelled || (!entry.directory && !BRWrite(output, input+offset, count))) { valid = NO; break; }
            crc = crc32(crc, input+offset, (uInt)count);
            produced += count; offset += count;
        }
    } else {
        z_stream stream = {0};
        stream.next_in = (Bytef *)input;
        stream.avail_in = (uInt)entry.compressed;
        if (inflateInit2(&stream, -MAX_WBITS) != Z_OK) valid = NO;
        else {
            int result = Z_OK;
            while (result == Z_OK && valid) {
                uint8_t buffer[65536];
                stream.next_out = buffer; stream.avail_out = sizeof(buffer);
                result = inflate(&stream, Z_NO_FLUSH);
                NSUInteger count = sizeof(buffer) - stream.avail_out;
                if (progress.cancelled || count > entry.expanded - produced ||
                    (!entry.directory && count && !BRWrite(output, buffer, count))) { valid = NO; break; }
                crc = crc32(crc, buffer, (uInt)count);
                produced += count;
            }
            valid &= result == Z_STREAM_END && stream.avail_in == 0;
            inflateEnd(&stream);
        }
    }
    close(output);
    if (!valid || produced != entry.expanded || crc != entry.crc)
        return BRFail(error, progress.cancelled ? @"Extension preparation was cancelled." : @"ZIP decompression, checksum or expanded-size validation failed.");
    return YES;
}
static NSData *BRReadFile(int root, NSString *path, NSUInteger maximum, NSError **error) {
    if (!BRRelativePath(path, NO)) { BRFail(error, @"Manifest references an unsafe package path."); return nil; }
    // Ancestors were created by the safe extractor; still never follow symlinks.
    NSArray *parts = [path componentsSeparatedByString:@"/"];
    int parent = dup(root);
    for (NSUInteger i = 0; parent >= 0 && i+1 < parts.count; i++) {
        int next = openat(parent, [parts[i] fileSystemRepresentation], O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
        close(parent); parent = next;
    }
    int file = parent < 0 ? -1 : openat(parent, [parts.lastObject fileSystemRepresentation], O_RDONLY|O_NOFOLLOW|O_CLOEXEC);
    if (parent >= 0) close(parent);
    struct stat info;
    if (file < 0 || fstat(file, &info) || !S_ISREG(info.st_mode) || info.st_size < 0 || (uint64_t)info.st_size > maximum) {
        if (file >= 0) close(file);
        BRFail(error, @"Manifest file or referenced resource is missing, invalid or too large."); return nil;
    }
    NSMutableData *data = [NSMutableData dataWithLength:(NSUInteger)info.st_size];
    NSUInteger offset = 0;
    while (offset < data.length) {
        ssize_t count = read(file, (uint8_t *)data.mutableBytes+offset, data.length-offset);
        if (count < 0 && errno == EINTR) continue;
        if (count <= 0) { close(file); BRFail(error, @"Cannot read extension resource."); return nil; }
        offset += (NSUInteger)count;
    }
    close(file);
    return data;
}

static NSArray<NSString *> *BRStrings(id value, NSError **error) {
    if (!value) return @[];
    if (![value isKindOfClass:NSArray.class] || [value count] > 256) { BRFail(error, @"Invalid manifest permission array."); return nil; }
    NSMutableOrderedSet *result = [NSMutableOrderedSet new];
    for (id entry in value) {
        if (!BRString(entry, 1024)) { BRFail(error, @"Invalid manifest permission string."); return nil; }
        [result addObject:entry];
    }
    return result.array;
}
static BOOL BRHostPattern(NSString *pattern, NSMutableOrderedSet *grants, NSMutableArray *warnings, NSError **error) {
    if ([pattern isEqual:@"<all_urls>"]) { [grants addObject:@"http://*/*"]; [grants addObject:@"https://*/*"]; return YES; }
    NSRange separator = [pattern rangeOfString:@"://"];
    if (separator.location == NSNotFound) return BRFail(error, @"Invalid host permission match pattern.");
    NSString *scheme = [pattern substringToIndex:separator.location];
    NSString *tail = [pattern substringFromIndex:NSMaxRange(separator)];
    if (![@[@"http",@"https",@"*"] containsObject:scheme]) {
        [warnings addObject:[NSString stringWithFormat:@"Host access to %@ is not granted by Broder.", pattern]];
        return YES;
    }
    NSRange slash = [tail rangeOfString:@"/"];
    if (slash.location == NSNotFound || slash.location == 0 || [tail containsString:@"\\"] || [tail containsString:@"#"] || [tail containsString:@"@"])
        return BRFail(error, @"Invalid HTTP(S) host permission pattern.");
    NSString *host = [tail substringToIndex:slash.location];
    if (![host isEqual:@"*"]) {
        NSString *domain = [host hasPrefix:@"*."] ? [host substringFromIndex:2] : host;
        if (!domain.length || [domain containsString:@"*"] || [domain containsString:@"%"] || [domain containsString:@" "] || [domain containsString:@"?"])
            return BRFail(error, @"Invalid host wildcard.");
        NSURLComponents *parsed = [NSURLComponents componentsWithString:[@"https://" stringByAppendingString:domain]];
        if (!parsed.host.length || parsed.port || parsed.user || parsed.password || parsed.path.length || parsed.query || parsed.fragment)
            return BRFail(error, @"Invalid host permission authority.");
    }
    if ([scheme isEqual:@"*"]) {
        [grants addObject:[@"http://" stringByAppendingString:tail]];
        [grants addObject:[@"https://" stringByAppendingString:tail]];
    } else [grants addObject:pattern];
    return YES;
}
static BOOL BRVersion(NSString *value) {
    if (!BRString(value, 32)) return NO;
    NSArray<NSString *> *parts = [value componentsSeparatedByString:@"."];
    if (parts.count > 4) return NO;
    BOOL nonzero = NO;
    for (NSString *part in parts) {
        if (!part.length || part.length > 5 || (part.length > 1 && [part hasPrefix:@"0"])) return NO;
        for (NSUInteger i = 0; i < part.length; i++) if ([part characterAtIndex:i] < '0' || [part characterAtIndex:i] > '9') return NO;
        if (part.integerValue > 65535) return NO;
        nonzero |= part.integerValue > 0;
    }
    return nonzero;
}
static BOOL BRResource(int root, id value, NSError **error) {
    if (!BRString(value, 1024) || !BRReadFile(root, value, BRMaxFile, error)) {
        if (error && !*error) BRFail(error, @"Invalid local extension resource.");
        return NO;
    }
    return YES;
}
static NSString *BRLocalizedManifestString(int root, NSDictionary *manifest, NSString *value, NSError **error) {
    if (![value hasPrefix:@"__MSG_"] || ![value hasSuffix:@"__"]) return value;
    NSString *locale = manifest[@"default_locale"];
    NSCharacterSet *characters = [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_@-"];
    if (!BRString(locale, 64) || [locale rangeOfCharacterFromSet:characters.invertedSet].location != NSNotFound || value.length <= 8) {
        BRFail(error, @"Localized manifest text requires a valid default_locale."); return nil;
    }
    NSData *data = BRReadFile(root, [NSString stringWithFormat:@"_locales/%@/messages.json", locale], 1024*1024, error);
    if (!data) return nil;
    id messages = [NSJSONSerialization JSONObjectWithData:data options:0 error:error];
    NSString *name = [[value substringWithRange:NSMakeRange(6, value.length-8)] lowercaseString];
    if (![messages isKindOfClass:NSDictionary.class]) { BRFail(error, @"Invalid default locale messages."); return nil; }
    id match = nil;
    for (NSString *key in messages) if ([[key lowercaseString] isEqual:name]) {
        if (match) { BRFail(error, @"Ambiguous localized manifest message."); return nil; }
        match = messages[key];
    }
    NSString *message = [match isKindOfClass:NSDictionary.class] ? match[@"message"] : nil;
    if (!BRString(message, 4096)) { BRFail(error, @"Localized manifest message is missing or invalid."); return nil; }
    return message;
}
static NSDictionary *BRMetadata(int root, NSString *identifier, BOOL publisher, NSData *package, NSError **error) {
    NSData *data = BRReadFile(root, @"manifest.json", 1024*1024, error);
    if (!data) return nil;
    id manifest = [NSJSONSerialization JSONObjectWithData:data options:0 error:error];
    if (![manifest isKindOfClass:NSDictionary.class]) { BRFail(error, @"Extension manifest must be a JSON object."); return nil; }
    id version = manifest[@"manifest_version"];
    if (![version isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)version) == CFBooleanGetTypeID() || [version doubleValue] != 3) {
        BRFail(error, @"Only Manifest V3 extensions can currently be prepared."); return nil;
    }
    if (!BRString(manifest[@"name"], 512) || !BRVersion(manifest[@"version"]) ||
        (manifest[@"description"] && ![manifest[@"description"] isEqual:@""] && !BRString(manifest[@"description"], 4096))) {
        BRFail(error, @"The manifest name, version or description is invalid."); return nil;
    }
    NSString *name = BRLocalizedManifestString(root, manifest, manifest[@"name"], error);
    if (!name) return nil;
    NSString *description = BRLocalizedManifestString(root, manifest, manifest[@"description"] ?: @"", error);
    if (!description || !BRString(name, 512)) { if (description) BRFail(error, @"Localized extension name is too long."); return nil; }
    if (manifest[@"key"]) {
        if (!BRString(manifest[@"key"], 16384)) { BRFail(error, @"Invalid manifest public key."); return nil; }
        NSData *key = [[NSData alloc] initWithBase64EncodedString:manifest[@"key"] options:NSDataBase64DecodingIgnoreUnknownCharacters];
        if (!key.length || ![BRKeyID(key) isEqual:identifier]) { BRFail(error, @"Manifest identity differs from the verified package."); return nil; }
    }
    NSArray *permissions = BRStrings(manifest[@"permissions"], error);
    NSArray *optional = BRStrings(manifest[@"optional_permissions"], error);
    NSArray *hosts = BRStrings(manifest[@"host_permissions"], error);
    NSArray *optionalHosts = BRStrings(manifest[@"optional_host_permissions"], error);
    if (!permissions || !optional || !hosts || !optionalHosts) return nil;
    NSMutableArray *warnings = [NSMutableArray new];
    NSMutableOrderedSet *requestedHosts = [NSMutableOrderedSet orderedSetWithArray:hosts];
    NSMutableOrderedSet *grantable = [NSMutableOrderedSet new];
    for (NSString *permission in permissions) {
        if ([permission containsString:@"://"] || [permission isEqual:@"<all_urls>"]) [requestedHosts addObject:permission];
    }
    id scripts = manifest[@"content_scripts"];
    if (scripts) {
        if (![scripts isKindOfClass:NSArray.class] || [scripts count] > 256) { BRFail(error, @"Invalid content script declarations."); return nil; }
        for (id script in scripts) {
            if (![script isKindOfClass:NSDictionary.class]) { BRFail(error, @"Invalid content script declaration."); return nil; }
            NSArray *matches = BRStrings(script[@"matches"], error);
            if (!matches.count) { BRFail(error, @"Content scripts require match patterns."); return nil; }
            [requestedHosts addObjectsFromArray:matches];
            for (NSString *resourceKind in @[@"js",@"css"]) {
                NSArray *resources = BRStrings(script[resourceKind], error);
                if (!resources) return nil;
                for (NSString *resource in resources) if (!BRResource(root, resource, error)) return nil;
            }
        }
    }
    for (NSString *host in requestedHosts) if (!BRHostPattern(host, grantable, warnings, error)) return nil;
    // Optional hosts appear in consent metadata but are not automatically granted.
    for (NSString *host in optionalHosts) if (!BRHostPattern(host, [NSMutableOrderedSet new], warnings, error)) return nil;
    id background = manifest[@"background"];
    if (background) {
        if (![background isKindOfClass:NSDictionary.class] || background[@"scripts"] || background[@"page"] ||
            !BRResource(root, background[@"service_worker"], error)) {
            if (error && !*error) BRFail(error, @"Manifest V3 background content must use a local service worker.");
            return nil;
        }
    }
    id action = manifest[@"action"];
    if (action) {
        if (![action isKindOfClass:NSDictionary.class]) { BRFail(error, @"Invalid extension action."); return nil; }
        if (action[@"default_popup"] && ![action[@"default_popup"] isEqual:@""] && !BRResource(root, action[@"default_popup"], error)) return nil;
    }
    NSSet *unsupported = [NSSet setWithArray:@[@"nativeMessaging",@"debugger",@"proxy",@"management",@"identity",@"identity.email",@"offscreen",@"enterprise.deviceAttributes",@"enterprise.hardwarePlatform",@"enterprise.networkingAttributes",@"enterprise.platformKeys",@"vpnProvider",@"webRequestBlocking"]];
    NSSet *known = [NSSet setWithArray:@[@"activeTab",@"alarms",@"clipboardWrite",@"contextMenus",@"cookies",@"declarativeNetRequest",@"declarativeNetRequestFeedback",@"declarativeNetRequestWithHostAccess",@"downloads",@"menus",@"sidePanel",@"notifications",@"scripting",@"storage",@"tabs",@"unlimitedStorage",@"webNavigation",@"webRequest"]];
    for (NSString *permission in [permissions arrayByAddingObjectsFromArray:optional]) {
        if ([unsupported containsObject:permission]) [warnings addObject:[NSString stringWithFormat:@"The requested %@ API is not supported by Broder.", permission]];
        else if (![known containsObject:permission] && ![permission containsString:@"://"] && ![permission isEqual:@"<all_urls>"])
            [warnings addObject:[NSString stringWithFormat:@"Compatibility of the requested %@ API has not been verified in Broder.", permission]];
    }
    for (NSString *feature in @[@"devtools_page",@"side_panel",@"chrome_url_overrides",@"chrome_settings_overrides",@"externally_connectable",@"oauth2"])
        if (manifest[feature]) [warnings addObject:[NSString stringWithFormat:@"The %@ manifest feature is not integrated with Broder.", feature]];
    if (manifest[@"update_url"]) [warnings addObject:@"The package's update_url is not used. Automatic extension updates are not enabled."];
    if (manifest[@"minimum_chrome_version"]) [warnings addObject:@"Chrome version requirements do not establish WebKit API compatibility."];
    [warnings addObject:@"Chrome Web Store signatures verify package identity, not WebKit compatibility. Unsupported runtime APIs may prevent this extension from working."];
    uint8_t hash[32]; CC_SHA256(package.bytes, (CC_LONG)package.length, hash);
    return @{
        @"id":identifier, @"name":name, @"version":manifest[@"version"],
        @"description":description, @"manifestVersion":@3,
        @"permissions":permissions, @"hostPermissions":requestedHosts.array,
        @"optionalPermissions":optional, @"optionalHostPermissions":optionalHosts,
        @"grantableHostPermissions":grantable.array, @"warnings":warnings,
        @"publisherVerified":@(publisher), @"packageSHA256":BRHex(hash, sizeof(hash))
    };
}
static NSDictionary *BRStage(NSData *data, NSString *identifier, NSURL *stagingRoot, BOOL requirePublisher, NSProgress *progress, NSURL **prepared, NSError **error) {
    *prepared = nil;
    if (!BRID(identifier) || !stagingRoot.isFileURL || !BRString(stagingRoot.path, 16384) || !stagingRoot.path.isAbsolutePath ||
        (stagingRoot.host.length && ![stagingRoot.host isEqual:@"localhost"]) || progress.cancelled) {
        BRFail(error, @"Invalid or cancelled extension preparation."); return nil;
    }
    BOOL publisher = NO;
    NSData *archive = BRVerifyCRX(data, identifier, requirePublisher, &publisher, error);
    if (!archive) return nil;
    NSArray<BRZipEntry *> *entries = BRZipIndex(archive, error);
    if (!entries) return nil;
    if (progress.cancelled) { BRFail(error, @"Extension preparation was cancelled."); return nil; }
    NSString *rootPath = stagingRoot.path;
    struct stat info;
    if (lstat(rootPath.fileSystemRepresentation, &info) != 0) {
        if (errno != ENOENT) { BRFail(error, @"Cannot inspect extension staging directory."); return nil; }
        if (![NSFileManager.defaultManager createDirectoryAtURL:stagingRoot withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:error]) return nil;
    }
    int root = open(rootPath.fileSystemRepresentation, O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
    if (root < 0 || fstat(root, &info) || info.st_uid != getuid() || (info.st_mode & 0022)) {
        if (root >= 0) close(root);
        BRFail(error, @"Extension staging must be a user-owned directory without group/world write access."); return nil;
    }
    NSString *name = [identifier stringByAppendingFormat:@"-%@", NSUUID.UUID.UUIDString];
    NSURL *directory = [stagingRoot URLByAppendingPathComponent:name isDirectory:YES];
    if (mkdirat(root, name.fileSystemRepresentation, 0700)) { close(root); BRFail(error, @"Cannot create extension staging directory."); return nil; }
    int output = openat(root, name.fileSystemRepresentation, O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC);
    close(root);
    BOOL success = output >= 0;
    NSDictionary *metadata = nil;
    for (BRZipEntry *entry in entries) {
        if (!success) break;
        success = BRExtractEntry(output, archive, entry, progress, error);
    }
    if (success) metadata = BRMetadata(output, identifier, publisher, data, error);
    if (output >= 0) close(output);
    if (!metadata || progress.cancelled) {
        [NSFileManager.defaultManager removeItemAtURL:directory error:nil];
        if (progress.cancelled || (error && !*error)) BRFail(error, @"Extension preparation failed or was cancelled.");
        return nil;
    }
    *prepared = directory;
    return metadata;
}
#if BRODER_EXTENSION_PACKAGE_TESTING
NSDictionary *BRPrepareExtensionPackageFixture(NSData *data, NSString *expectedID, NSURL *stagingRoot, BOOL requirePublisher, NSURL **packageDirectory, NSError **error) {
    return BRStage(data, expectedID, stagingRoot, requirePublisher, [NSProgress progressWithTotalUnitCount:1], packageDirectory, error);
}
#endif

static BOOL BRDownloadURL(NSURL *url) {
    if (![url.scheme isEqual:@"https"] || url.user || url.password || url.fragment || (url.port && url.port.integerValue != 443)) return NO;
    return ([url.host isEqual:@"clients2.google.com"] && [url.path isEqual:@"/service/update2/crx"]) ||
        ([url.host isEqual:@"clients2.googleusercontent.com"] && [url.path hasPrefix:@"/crx/blobs/"]);
}
#if BRODER_EXTENSION_PACKAGE_TESTING
BOOL BRPackageDownloadURLIsAllowedFixture(NSURL *url) { return BRDownloadURL(url); }
#endif
@interface BRPackageDownload : NSObject <NSURLSessionDataDelegate, NSURLSessionTaskDelegate>
@property NSProgress *progress;
@property NSURLSession *session;
@property NSURLSessionDataTask *task;
@property NSMutableData *data;
@property NSURL *staging;
@property NSString *identifier;
@property (copy) void (^completion)(NSURL *, NSString *, NSDictionary *, NSError *);
@property NSLock *lock;
@property BOOL completed;
@property NSUInteger redirects;
@property NSError *failure;
@end
@implementation BRPackageDownload
- (void)finishDirectory:(NSURL *)directory metadata:(NSDictionary *)metadata error:(NSError *)error {
    [self.lock lock];
    if (self.completed) { [self.lock unlock]; return; }
    self.completed = YES;
    [self.lock unlock];
    [self.session invalidateAndCancel];
    self.session = nil; self.task = nil; self.data = nil;
    self.progress.cancellationHandler = nil;
    dispatch_async(dispatch_get_main_queue(), ^{
        NSError *finalError = error;
        NSURL *finalDirectory = directory;
        NSDictionary *finalMetadata = metadata;
        if (self.progress.cancelled) {
            if (directory) [NSFileManager.defaultManager removeItemAtURL:directory error:nil];
            finalError = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:@{NSLocalizedDescriptionKey:@"Extension preparation was cancelled."}];
            finalDirectory = nil; finalMetadata = nil;
        }
        self.progress.completedUnitCount = self.progress.totalUnitCount;
        self.completion(finalDirectory, finalDirectory ? self.identifier : nil, finalMetadata, finalError);
        self.completion = nil;
    });
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))completion {
    if (++self.redirects > 5 || !BRDownloadURL(request.URL) || self.progress.cancelled) {
        NSError *failure; BRFail(&failure, @"The store download redirected to an unapproved address."); self.failure = failure;
        completion(nil); [task cancel]; return;
    }
    NSMutableURLRequest *safe = [request mutableCopy];
    [safe setValue:nil forHTTPHeaderField:@"Cookie"];
    [safe setValue:nil forHTTPHeaderField:@"Authorization"];
    completion(safe);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(NSURLSessionResponseDisposition))completion {
    if (![response isKindOfClass:NSHTTPURLResponse.class] || [(NSHTTPURLResponse *)response statusCode] != 200 ||
        !BRDownloadURL(response.URL) || response.expectedContentLength > (int64_t)BRMaxPackage || self.progress.cancelled) {
        NSError *failure; BRFail(&failure, @"The Chrome Web Store did not return a bounded extension package."); self.failure = failure;
        completion(NSURLSessionResponseCancel); return;
    }
    completion(NSURLSessionResponseAllow);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    if (self.progress.cancelled || data.length > BRMaxPackage - self.data.length) {
        NSError *failure; BRFail(&failure, @"The extension download exceeded its size limit or was cancelled."); self.failure = failure;
        [task cancel]; return;
    }
    [self.data appendData:data];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if (error || self.failure || self.progress.cancelled) {
        [self finishDirectory:nil metadata:nil error:self.failure ?: error];
        return;
    }
    NSData *download = [self.data copy];
    self.data = nil;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        @autoreleasepool {
            NSError *failure;
            NSURL *directory;
            NSDictionary *metadata = BRStage(download, self.identifier, self.staging, YES, self.progress, &directory, &failure);
            [self finishDirectory:directory metadata:metadata error:failure];
        }
    });
}
@end

NSProgress *BRPrepareChromeWebStorePackage(NSString *source, NSURL *stagingRoot, void (^completion)(NSURL *, NSString *, NSDictionary *, NSError *)) {
    NSProgress *progress = [NSProgress progressWithTotalUnitCount:1];
    progress.cancellable = YES;
    NSString *identifier = BRChromeWebStoreID(source);
    if (!identifier || !stagingRoot.isFileURL) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSError *error;
            BRFail(&error, @"Open an exact Chrome Web Store extension listing to prepare an installation.");
            completion(nil, nil, nil, error);
        });
        return progress;
    }
    BRPackageDownload *download = [BRPackageDownload new];
    download.progress = progress; download.identifier = identifier; download.staging = [stagingRoot copy];
    download.completion = completion; download.lock = [NSLock new]; download.data = [NSMutableData new];
    // Chromium's current store endpoint, observed 2026-10-21. prodversion is the
    // update protocol's package-selection parameter, not an engine compatibility
    // claim; manifest/API compatibility is checked separately before activation.
    NSURLComponents *url = [NSURLComponents componentsWithString:@"https://clients2.google.com/service/update2/crx"];
    url.queryItems = @[
        [NSURLQueryItem queryItemWithName:@"response" value:@"redirect"],
        [NSURLQueryItem queryItemWithName:@"prodversion" value:@"158.0.0.0"],
        [NSURLQueryItem queryItemWithName:@"acceptformat" value:@"crx3"],
        [NSURLQueryItem queryItemWithName:@"x" value:[NSString stringWithFormat:@"id=%@&installsource=ondemand&uc", identifier]]
    ];
    NSURLSessionConfiguration *configuration = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    configuration.HTTPCookieStorage = nil;
    configuration.HTTPShouldSetCookies = NO;
    configuration.URLCache = nil;
    configuration.URLCredentialStorage = nil;
    configuration.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    configuration.timeoutIntervalForRequest = 30;
    configuration.timeoutIntervalForResource = 120;
    NSOperationQueue *queue = [NSOperationQueue new];
    queue.maxConcurrentOperationCount = 1;
    download.session = [NSURLSession sessionWithConfiguration:configuration delegate:download delegateQueue:queue];
    download.task = [download.session dataTaskWithURL:url.URL];
    __weak BRPackageDownload *weakDownload = download;
    progress.cancellationHandler = ^{ [weakDownload.task cancel]; };
    if (progress.cancelled) [download.task cancel]; else [download.task resume];
    return progress;
}
