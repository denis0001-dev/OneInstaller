#import "cli.h"
#import <TSUtil.h>
#include <locale.h>
#include <sys/ioctl.h>
#include <unistd.h>
#include <wchar.h>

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

static BOOL useColor(FILE *stream)
{
    const char *term = getenv("TERM");
    return isatty(fileno(stream)) && !getenv("NO_COLOR") && (!term || strcmp(term, "dumb") != 0);
}

static void styled(FILE *stream, const char *color, NSString *text)
{
    if (useColor(stream)) fprintf(stream, "\033[%sm", color);
    fprintf(stream, "%s", text.UTF8String ?: "");
    if (useColor(stream)) fputs("\033[0m", stream);
}

static NSString *usageForCommand(NSString *command)
{
    if (!command) return nil;
    NSDictionary *usage = @{
        @"install": @"install [--force] [--installd] <file.ipa|http(s)://URL>",
        @"uninstall": @"uninstall [--custom|--installd] <bundle-id>",
        @"list": @"list [--json|--plain]",
        @"info": @"info [--json] <bundle-id>",
        @"enable-jit": @"enable-jit <bundle-id>",
        @"refresh": @"refresh",
        @"rebuild": @"rebuild",
        @"url-scheme": @"url-scheme <enable|disable>"
    };
    return usage[command];
}

static void printUsage(FILE *stream, NSString *command)
{
    NSString *specific = usageForCommand(command);
    styled(stream, "1;36", @"Usage");
    if (specific) {
        fprintf(stream, ": oneinstaller %s\n", specific.UTF8String);
        return;
    }
    fputs(": oneinstaller <command> [options]\n\n", stream);
    styled(stream, "1", @"Commands\n");
    fputs("  install       Install an IPA from a file or URL\n"
          "  uninstall     Remove a managed app by bundle ID\n"
          "  list          Show managed apps\n"
          "  info          Show details for one app\n"
          "  enable-jit    Enable JIT for an app\n"
          "  refresh       Refresh app registrations\n"
          "  rebuild       Rebuild the icon cache and restart backboardd\n"
          "  url-scheme    Enable or disable the URL scheme\n"
          "  help          Show help, optionally for a command\n\n", stream);
    styled(stream, "1", @"Examples\n");
    fputs("  oneinstaller install /path/to/App.ipa\n"
          "  oneinstaller list\n"
          "  oneinstaller info com.example.app\n"
          "  oneinstaller help install\n\n"
          "Run as root. Use list --json for scripts. Set NO_COLOR to disable colors.\n", stream);
}

// Keep terminal control characters out of app names and tabular output.
static NSString *displayText(id value)
{
    if (![value isKindOfClass:NSString.class]) return @"";
    return [[value componentsSeparatedByCharactersInSet:NSCharacterSet.controlCharacterSet]
            componentsJoinedByString:@" "];
}

static int textWidth(NSString *text)
{
    NSData *data = [text dataUsingEncoding:NSUTF32LittleEndianStringEncoding];
    const uint32_t *chars = data.bytes;
    int width = 0;
    for (NSUInteger i = 0; i < data.length / sizeof(uint32_t); i++) {
        int n = wcwidth((wchar_t)chars[i]);
        width += n < 0 ? 1 : n;
    }
    return width;
}

static NSString *fitText(NSString *text, int width)
{
    NSMutableString *out = [NSMutableString new];
    int used = 0;
    BOOL clipped = textWidth(text) > width;
    int limit = width - (clipped ? 1 : 0);
    for (NSUInteger i = 0; i < text.length;) {
        NSRange range = [text rangeOfComposedCharacterSequenceAtIndex:i];
        NSString *part = [text substringWithRange:range];
        int n = textWidth(part);
        if (used + n > limit) break;
        [out appendString:part];
        used += n;
        i = NSMaxRange(range);
    }
    if (clipped && width > 0) { [out appendString:@"…"]; used++; }
    while (used++ < width) [out appendString:@" "];
    return out;
}

static NSDictionary *appInfo(NSString *path);

static NSString *rule(NSString *left, NSString *middle, NSString *right,
                      int name, int version, int identifier)
{
    NSMutableString *line = [NSMutableString stringWithString:left];
    int sizes[] = {name, version, identifier};
    for (int i = 0; i < 3; i++) {
        for (int j = 0; j < sizes[i] + 2; j++) [line appendString:@"─"];
        [line appendString:i == 2 ? right : middle];
    }
    return line;
}

static void printRow(NSString *name, NSString *version, NSString *identifier,
                     int nw, int vw, int iw, BOOL header)
{
    styled(stdout, "2", @"│ ");
    styled(stdout, header ? "1;36" : "1", fitText(name, nw));
    styled(stdout, "2", @" │ ");
    styled(stdout, header ? "1;36" : "33", fitText(version, vw));
    styled(stdout, "2", @" │ ");
    styled(stdout, header ? "1;36" : "36", fitText(identifier, iw));
    styled(stdout, "2", @" │\n");
}

static BOOL printJSON(id object)
{
    NSError *error = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:object options:0 error:&error];
    if (!data) {
        fprintf(stderr, "Could not encode JSON: %s\n", error.localizedDescription.UTF8String ?: "unknown error");
        return NO;
    }
    fwrite(data.bytes, 1, data.length, stdout);
    fputc('\n', stdout);
    return YES;
}

static NSDictionary *appRecord(NSString *path)
{
    NSDictionary *info = appInfo(path);
    NSString *identifier = info[@"CFBundleIdentifier"];
    if (![identifier isKindOfClass:NSString.class] || !identifier.length) return nil;
    return @{@"identifier": identifier,
             @"name": displayText(info[@"CFBundleDisplayName"] ?: info[@"CFBundleName"] ?: identifier),
             @"version": displayText(info[@"CFBundleShortVersionString"]),
             @"path": path};
}

static void printApps(NSArray<NSDictionary *> *apps, BOOL plain)
{
    if (plain || !isatty(STDOUT_FILENO)) {
        for (NSDictionary *app in apps)
            printf("%s\t%s\t%s\n", displayText(app[@"identifier"]).UTF8String,
                   app[@"version"] ? [app[@"version"] UTF8String] : "", [app[@"name"] UTF8String]);
        return;
    }
    if (!apps.count) { puts("No OneInstaller-managed apps installed."); return; }
    setlocale(LC_CTYPE, "");
    struct winsize size = {0};
    int columns = ioctl(STDOUT_FILENO, TIOCGWINSZ, &size) == 0 && size.ws_col ? size.ws_col : 100;
    if (columns > 160) columns = 160;
    if (columns < 42) {
        for (NSDictionary *app in apps) {
            styled(stdout, "1;36", app[@"name"]);
            printf("  %s\n  %s\n", [app[@"version"] UTF8String], [app[@"identifier"] UTF8String]);
        }
        return;
    }
    int nw = 4, vw = 7, iw = 9;
    for (NSDictionary *app in apps) {
        nw = MAX(nw, MIN(30, textWidth(app[@"name"])));
        vw = MAX(vw, MIN(16, textWidth(app[@"version"])));
        iw = MAX(iw, MIN(64, textWidth(displayText(app[@"identifier"]))));
    }
    while (nw + vw + iw + 10 > columns && nw > 4) nw--;
    while (nw + vw + iw + 10 > columns && vw > 7) vw--;
    while (nw + vw + iw + 10 > columns && iw > 9) iw--;
    styled(stdout, "2", rule(@"┌", @"┬", @"┐\n", nw, vw, iw));
    printRow(@"Name", @"Version", @"Bundle ID", nw, vw, iw, YES);
    styled(stdout, "2", rule(@"├", @"┼", @"┤\n", nw, vw, iw));
    for (NSDictionary *app in apps)
        printRow(app[@"name"], app[@"version"], displayText(app[@"identifier"]), nw, vw, iw, NO);
    styled(stdout, "2", rule(@"└", @"┴", @"┘\n", nw, vw, iw));
    styled(stdout, "2", [NSString stringWithFormat:@"%lu app%@\n", (unsigned long)apps.count, apps.count == 1 ? @"" : @"s"]);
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
    if (!command) {
        styled(stderr, "1;31", @"No command specified.\n");
        printUsage(stderr, nil);
        *status = 64;
        return nil;
    }
    if ([command isEqualToString:@"help"] || [command isEqualToString:@"--help"] ||
        [command isEqualToString:@"-h"]) {
        NSString *topic = arguments.count == 2 ? arguments[1] : nil;
        if (arguments.count > 2 || (topic && !usageForCommand(topic))) {
            styled(stderr, "1;31", @"Unknown help topic.\n");
            printUsage(stderr, nil);
            *status = 64;
            return nil;
        }
        printUsage(stdout, topic);
        return nil;
    }
    if (arguments.count == 2 && usageForCommand(command) &&
        ([arguments[1] isEqualToString:@"--help"] || [arguments[1] isEqualToString:@"-h"])) {
        printUsage(stdout, command);
        return nil;
    }
    if ([command isEqualToString:@"list"]) {
        BOOL json = arguments.count == 2 && [arguments[1] isEqualToString:@"--json"];
        BOOL plain = arguments.count == 2 && [arguments[1] isEqualToString:@"--plain"];
        if (arguments.count != 1 && !json && !plain) goto usage;
        NSMutableArray *apps = [NSMutableArray new];
        for (NSString *path in [trollStoreInstalledAppBundlePaths() sortedArrayUsingSelector:@selector(compare:)]) {
            NSDictionary *record = appRecord(path);
            if (record) [apps addObject:record];
        }
        if (json) { if (!printJSON(apps)) *status = 1; return nil; }
        if (!plain && isatty(STDOUT_FILENO)) {
            [apps sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
                NSComparisonResult order = [a[@"name"] caseInsensitiveCompare:b[@"name"]];
                return order == NSOrderedSame ? [a[@"identifier"] compare:b[@"identifier"]] : order;
            }];
        }
        printApps(apps, plain);
        return nil;
    }
    if ([command isEqualToString:@"info"] && (arguments.count == 2 ||
        (arguments.count == 3 && [arguments[1] isEqualToString:@"--json"]))) {
        BOOL json = arguments.count == 3;
        NSString *identifier = arguments.lastObject;
        NSString *path = managedAppPath(identifier);
        if (!path) {
            fprintf(stderr, "OneInstaller app not found: %s\n", identifier.UTF8String);
            *status = 1;
            return nil;
        }
        if (json) {
            NSDictionary *record = appRecord(path);
            if (!record || !printJSON(record)) *status = 1;
            return nil;
        }
        NSDictionary *info = appInfo(path);
        if (isatty(STDOUT_FILENO)) {
            styled(stdout, "1;36", displayText(info[@"CFBundleDisplayName"] ?: info[@"CFBundleName"] ?: identifier));
            fputc('\n', stdout);
            styled(stdout, "2", @"  Identifier  ");
            printf("%s\n", identifier.UTF8String);
            styled(stdout, "2", @"  Version     ");
            printf("%s\n", displayText(info[@"CFBundleShortVersionString"]).UTF8String);
            styled(stdout, "2", @"  Path        ");
            printf("%s\n", displayText(path).UTF8String);
            return nil;
        }
        printf("Identifier: %s\nName: %s\nVersion: %s\nPath: %s\n",
               identifier.UTF8String,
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
    fprintf(stderr, "Invalid command or arguments: %s\n", command.UTF8String);
    printUsage(stderr, command);
    *status = 64;
    return nil;
}
