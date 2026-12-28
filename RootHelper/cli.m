#import "cli.h"
#import <TSUtil.h>

static NSString *downloadedIPA;

void oneInstallerCLICleanup(void)
{
    if (downloadedIPA) {
        [[NSFileManager defaultManager] removeItemAtPath:downloadedIPA error:nil];
        downloadedIPA = nil;
    }
}

static NSString *downloadIPA(NSURL *url)
{
    NSString *destination = [NSTemporaryDirectory() stringByAppendingPathComponent:
                             [NSString stringWithFormat:@"oneinstaller-%@.ipa", NSUUID.UUID.UUIDString]];
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block BOOL success = NO;
    NSURLSessionConfiguration *configuration = NSURLSessionConfiguration.defaultSessionConfiguration;
    configuration.timeoutIntervalForRequest = 60;
    configuration.timeoutIntervalForResource = 3600;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:configuration];
    [[session downloadTaskWithURL:url completionHandler:^(NSURL *location, NSURLResponse *response, NSError *error) {
        NSInteger code = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        if (!error && code >= 200 && code < 300 && location) {
            success = [[NSFileManager defaultManager] moveItemAtURL:location toURL:[NSURL fileURLWithPath:destination] error:&error];
        }
        if (!success) fprintf(stderr, "Download failed (HTTP %ld): %s\n", (long)code,
                              error.localizedDescription.UTF8String ?: "no downloaded file");
        dispatch_semaphore_signal(done);
    }] resume];
    dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
    [session finishTasksAndInvalidate];
    if (!success) return nil;
    downloadedIPA = destination;
    return destination;
}

static void printUsage(FILE *stream)
{
    fprintf(stream,
            "Usage: oneinstaller <command> [arguments]\n"
            "  install [--force] [--installd] <file.ipa|http(s)://URL>\n"
            "  uninstall [--installd|--custom] <bundle-id>\n"
            "  list\n"
            "  info <bundle-id>\n"
            "  enable-jit <bundle-id>\n"
            "  refresh\n"
            "  rebuild\n"
            "  url-scheme <enable|disable>\n"
            "Run as root. Install defaults to the GUI's custom method.\n");
}

static NSDictionary *appInfo(NSString *path)
{
    return [NSDictionary dictionaryWithContentsOfFile:[path stringByAppendingPathComponent:@"Info.plist"]];
}

static NSString *managedAppPath(NSString *identifier)
{
    for (NSString *path in trollStoreInstalledAppBundlePaths()) {
        if ([appInfo(path)[@"CFBundleIdentifier"] isEqualToString:identifier]) return path;
    }
    return nil;
}

NSArray<NSString *> *oneInstallerCLIArguments(NSArray<NSString *> *arguments, int *status)
{
    *status = 0;
    NSString *command = arguments.firstObject;
    if (!command || [command isEqualToString:@"help"] || [command isEqualToString:@"--help"] ||
        [command isEqualToString:@"-h"]) {
        printUsage(stdout);
        return nil;
    }
    if ([command isEqualToString:@"list"] && arguments.count == 1) {
        for (NSString *path in [trollStoreInstalledAppBundlePaths() sortedArrayUsingSelector:@selector(compare:)]) {
            NSDictionary *info = appInfo(path);
            NSString *identifier = info[@"CFBundleIdentifier"];
            if (identifier) printf("%s\t%s\t%s\n", identifier.UTF8String,
                                   [info[@"CFBundleShortVersionString"] ?: @"" description].UTF8String,
                                   [info[@"CFBundleDisplayName"] ?: info[@"CFBundleName"] ?: @"" description].UTF8String);
        }
        return nil;
    }
    if ([command isEqualToString:@"info"] && arguments.count == 2) {
        NSString *path = managedAppPath(arguments[1]);
        if (!path) {
            fprintf(stderr, "OneInstaller app not found: %s\n", arguments[1].UTF8String);
            *status = 1;
            return nil;
        }
        NSDictionary *info = appInfo(path);
        printf("Identifier: %s\nName: %s\nVersion: %s\nPath: %s\n",
               arguments[1].UTF8String,
               [info[@"CFBundleDisplayName"] ?: info[@"CFBundleName"] ?: @"" description].UTF8String,
               [info[@"CFBundleShortVersionString"] ?: @"" description].UTF8String, path.UTF8String);
        return nil;
    }
    if ([command isEqualToString:@"install"]) {
        BOOL force = NO, installd = NO, options = YES;
        NSString *file = nil;
        for (NSString *arg in [arguments subarrayWithRange:NSMakeRange(1, arguments.count - 1)]) {
            if (options && [arg isEqualToString:@"--"]) { options = NO; continue; }
            if (options && [arg isEqualToString:@"--force"]) { force = YES; continue; }
            if (options && [arg isEqualToString:@"--installd"]) { installd = YES; continue; }
            if (file || (options && [arg hasPrefix:@"-"])) goto usage;
            file = arg;
        }
        if (!file) goto usage;
        NSURL *url = [NSURL URLWithString:file];
        if ([url.scheme.lowercaseString isEqualToString:@"http"] || [url.scheme.lowercaseString isEqualToString:@"https"]) {
            if (!url.host.length || !(file = downloadIPA(url))) {
                *status = 1;
                return nil;
            }
        }
        file = [file stringByExpandingTildeInPath];
        if (!file.isAbsolutePath) file = [[[NSFileManager defaultManager] currentDirectoryPath] stringByAppendingPathComponent:file];
        BOOL directory = NO;
        if (![[NSFileManager defaultManager] fileExistsAtPath:file isDirectory:&directory] || directory) {
            fprintf(stderr, "IPA not found: %s\n", file.UTF8String);
            *status = 1;
            return nil;
        }
        NSMutableArray *result = [NSMutableArray arrayWithObject:@"install"];
        if (force) [result addObject:@"force"];
        [result addObject:installd ? @"installd" : @"custom"];
        [result addObject:file];
        return result;
    }
    if ([command isEqualToString:@"uninstall"]) {
        BOOL custom = arguments.count == 3 && [arguments[1] isEqualToString:@"--custom"];
        BOOL installd = arguments.count == 3 && [arguments[1] isEqualToString:@"--installd"];
        if ((!custom && !installd && arguments.count != 2) || [arguments.lastObject hasPrefix:@"-"]) goto usage;
        NSString *identifier = arguments.lastObject;
        if (!managedAppPath(identifier)) {
            fprintf(stderr, "OneInstaller app not found: %s\n", identifier.UTF8String);
            *status = 1;
            return nil;
        }
        return @[@"uninstall", installd ? @"installd" : @"custom", identifier];
    }
    if ([command isEqualToString:@"enable-jit"] && arguments.count == 2)
        return @[@"enable-jit", arguments[1]];
    if ([command isEqualToString:@"refresh"] && arguments.count == 1) return @[@"refresh"];
    if ([command isEqualToString:@"rebuild"] && arguments.count == 1) return @[@"refresh-all"];
    if ([command isEqualToString:@"url-scheme"] && arguments.count == 2 &&
        ([arguments[1] isEqualToString:@"enable"] || [arguments[1] isEqualToString:@"disable"]))
        return arguments;
usage:
    printUsage(stderr);
    *status = 64;
    return nil;
}
