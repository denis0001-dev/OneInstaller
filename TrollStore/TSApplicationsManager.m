#import "TSApplicationsManager.h"
#import <Foundation/Foundation.h>
#include <sys/wait.h>
#include <unistd.h>
#import <TSUtil.h>
extern NSUserDefaults* trollStoreUserDefaults();

@implementation TSApplicationsManager

+ (instancetype)sharedInstance
{
    static TSApplicationsManager *sharedInstance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sharedInstance = [[TSApplicationsManager alloc] init];
    });
    return sharedInstance;
}

// Runs a shell task and returns its exit status; stdout/stderr go to *logOut.
static int TSRunTask(NSString *path, NSArray *args, NSString **logOut)
{
    NSMutableArray *parts = [NSMutableArray array];
    [parts addObject:[NSString stringWithFormat:@"'%@'", path]];
    for (NSString *arg in args)
    {
        NSString *escaped = [arg stringByReplacingOccurrencesOfString:@"'" withString:@"'\\''"];
        [parts addObject:[NSString stringWithFormat:@"'%@'", escaped]];
    }
    NSString *cmd = [parts componentsJoinedByString:@" "];
    FILE *pipe = popen(cmd.UTF8String, "r");
    if (!pipe) return -1;
    NSMutableData *data = [NSMutableData data];
    uint8_t buf[4096];
    size_t n;
    while ((n = fread(buf, 1, sizeof(buf), pipe)) > 0) [data appendBytes:buf length:n];
    int status = pclose(pipe);
    if (logOut) *logOut = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    return WIFEXITED(status) ? WEXITSTATUS(status) : status;
}

static NSString *TSSimulatorUDID(void)
{
    return NSProcessInfo.processInfo.environment[@"SIMULATOR_UDID"];
}

static void TSPostProgress(NSString *status)
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:@"TSInstallProgressNotification" object:nil userInfo:@{@"status": status}];
    });
}

// Simulator stand-in for the root helper's install: unpack the IPA into
// /var/containers/Bundle/Application with the TrollStore marker (which is
// what the app list scans) and register the bundle with lsd via simctl.
- (int)simulatedInstallIpa:(NSString *)ipaPath udid:(NSString *)udid log:(NSString **)logOut
{
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    [fm createDirectoryAtPath:tmp withIntermediateDirectories:YES attributes:nil error:nil];
    TSPostProgress(@"Unpacking IPA…");
    int ret = TSRunTask(@"/usr/bin/unzip", @[@"-qq", ipaPath, @"-d", tmp], logOut);
    if (ret != 0) return 168;
    usleep(800 * 1000);

    NSString *payload = [tmp stringByAppendingPathComponent:@"Payload"];
    NSArray *apps = [fm contentsOfDirectoryAtPath:payload error:nil] ?: @[];
    NSString *appBundle = nil;
    for (NSString *item in apps)
    {
        if ([item.pathExtension isEqualToString:@"app"]) { appBundle = [payload stringByAppendingPathComponent:item]; break; }
    }
    if (!appBundle) return 167;

    // Replace any existing install of the same bundle id.
    NSString *containers = @"/var/containers/Bundle/Application";
    [fm createDirectoryAtPath:containers withIntermediateDirectories:YES attributes:nil error:nil];
    for (NSString *container in [fm contentsOfDirectoryAtPath:containers error:nil] ?: @[])
    {
        NSString *dir = [containers stringByAppendingPathComponent:container];
        for (NSString *item in [fm contentsOfDirectoryAtPath:dir error:nil] ?: @[])
        {
            if (![item.pathExtension isEqualToString:@"app"]) continue;
            NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:[item stringByAppendingPathComponent:@"Info.plist"]]];
            NSString *existingId = info[@"CFBundleIdentifier"];
            if (existingId)
            {
                NSDictionary *newInfo = [NSDictionary dictionaryWithContentsOfFile:[appBundle stringByAppendingPathComponent:@"Info.plist"]];
                if ([newInfo[@"CFBundleIdentifier"] isEqual:existingId]) [fm removeItemAtPath:dir error:nil];
            }
        }
    }

    NSString *container = [containers stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    [fm createDirectoryAtPath:container withIntermediateDirectories:YES attributes:nil error:nil];
    TSPostProgress(@"Copying app bundle…");
    if (![fm copyItemAtPath:appBundle toPath:[container stringByAppendingPathComponent:appBundle.lastPathComponent] error:nil]) return 178;
    if (![fm createFileAtPath:[container stringByAppendingPathComponent:@"_TrollStoreLite"] contents:nil attributes:nil]) return 177;
    usleep(800 * 1000);

    // Register with lsd in the background: xcrun can be slow to answer inside
    // the simulator app, and the marker above is what the app list needs.
    TSPostProgress(@"Registering with LaunchServices…");
    NSString *quoted = [NSString stringWithFormat:@"'%@'", [container stringByAppendingPathComponent:appBundle.lastPathComponent]];
    FILE *bg = popen([NSString stringWithFormat:@"/usr/bin/xcrun simctl install %@ %@ >/dev/null 2>&1 &", udid, quoted].UTF8String, "r");
    if (!bg) return 181;
    pclose(bg);
    usleep(800 * 1000);
    [[NSNotificationCenter defaultCenter] postNotificationName:@"ApplicationsChanged" object:nil];
    return 0;
}

- (int)simulatedUninstallWithId:(NSString *)appId udid:(NSString *)udid
{
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *containers = @"/var/containers/Bundle/Application";
    for (NSString *container in [fm contentsOfDirectoryAtPath:containers error:nil] ?: @[])
    {
        NSString *dir = [containers stringByAppendingPathComponent:container];
        for (NSString *item in [fm contentsOfDirectoryAtPath:dir error:nil] ?: @[])
        {
            if (![item.pathExtension isEqualToString:@"app"]) continue;
            NSDictionary *info = [NSDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:[item stringByAppendingPathComponent:@"Info.plist"]]];
            if ([info[@"CFBundleIdentifier"] isEqual:appId])
            {
                [fm removeItemAtPath:dir error:nil];
                return TSRunTask(@"/usr/bin/xcrun", @[@"simctl", @"uninstall", udid, appId], nil);
            }
        }
    }
    return 0;
}

- (NSArray*)installedAppPaths
{
    return trollStoreInstalledAppBundlePaths();
}

- (NSError*)errorForCode:(int)code
{
    NSString* errorDescription = @"Unknown Error";
    switch(code)
    {
        // IPA install errors
        case 166:
        errorDescription = @"The IPA file does not exist or is not accessible.";
        break;
        case 167:
        errorDescription = @"The IPA file does not appear to contain an app.";
        break;
        case 168:
        errorDescription = @"Failed to extract IPA file.";
        break;
        case 169:
        errorDescription = @"Failed to extract update tar file.";
        break;
        // App install errors
        case 170:
        errorDescription = @"Failed to create container for app bundle.";
        break;
        case 171:
        errorDescription = @"A non "APP_NAME@" or a "OTHER_APP_NAME@" app with the same identifier is already installed. If you are absolutely sure it is not, you can force install it.";
        break;
        case 172:
        errorDescription = @"The app does not contain an Info.plist file.";
        break;
        case 173:
        errorDescription = @"The app is not signed with a fake CoreTrust certificate and ldid is not installed. Install ldid in the settings tab and try again.";
        break;
        case 174:
        errorDescription = @"The app's main executable does not exist.";
        break;
        case 175: {
            //if (@available(iOS 16, *)) {
            //    errorDescription = @"Failed to sign the app.";
            //}
            //else {
                errorDescription = @"Failed to sign the app. ldid returned a non zero status code.";
            //}
        }
        break;
        case 176:
        errorDescription = @"The app's Info.plist is missing required values.";
        break;
        case 177:
        errorDescription = @"Failed to mark app as TrollStore app.";
        break;
        case 178:
        errorDescription = @"Failed to copy app bundle.";
        break;
        case 179:
        errorDescription = @"The app you tried to install has the same identifier as a system app already installed on the device. The installation has been prevented to protect you from possible bootloops or other issues.";
        break;
        case 180:
        errorDescription = @"The app you tried to install has an encrypted main binary, which cannot have the CoreTrust bypass applied to it. Please ensure you install decrypted apps.";
        break;
        case 181:
        errorDescription = @"Failed to add app to icon cache.";
        break;
        case 182:
        errorDescription = @"The app was installed successfully, but requires developer mode to be enabled to run. After rebooting, select \"Turn On\" to enable developer mode.";
        break;
        case 183:
        errorDescription = @"Failed to enable developer mode.";
        break;
        case 184:
        errorDescription = @"The app was installed successfully, but has additional binaries that are encrypted (e.g. extensions, plugins). The app itself should work, but you may experience broken functionality as a result.";
        break;
        case 185:
        errorDescription = @"Failed to sign the app. The CoreTrust bypass returned a non zero status code.";
        break;
        case TSRootSpawnFailed:
        errorDescription = @"The installation helper could not be launched. Check that trollstorehelper is present and executable in the app bundle.";
        break;
        case TSRootCaptureFailed:
        errorDescription = @"The installation helper's output or process status could not be read.";
        break;
        case TSRootSignaled:
        errorDescription = @"The installation helper terminated unexpectedly.";
        break;
        default:
        errorDescription = [NSString stringWithFormat:@"The installation helper failed with status %d.", code];
        break;
    }

    NSError* error = [NSError errorWithDomain:TrollStoreErrorDomain code:code userInfo:@{NSLocalizedDescriptionKey : errorDescription}];
    return error;
}

- (int)installIpa:(NSString*)pathToIpa force:(BOOL)force log:(NSString**)logOut
{
    NSString* udid = TSSimulatorUDID();
    if (udid) return [self simulatedInstallIpa:pathToIpa udid:udid log:logOut];

    NSMutableArray* args = [NSMutableArray new];
    [args addObject:@"install"];
    if(force)
    {
        [args addObject:@"force"];
    }
    NSNumber* installationMethodToUseNum = [trollStoreUserDefaults() objectForKey:@"installationMethod"];
    int installationMethodToUse = installationMethodToUseNum ? installationMethodToUseNum.intValue : 1;
    if(installationMethodToUse == 1)
    {
        [args addObject:@"custom"];
    }
    else
    {
        [args addObject:@"installd"];
    }
    [args addObject:pathToIpa];

    TSPostProgress(@"Installing with trollstorehelper…");
    NSString* stdoutLog = nil;
    NSString* stderrLog = nil;
    int ret = spawnRoot(rootHelperPath(), args, &stdoutLog, &stderrLog);
    if(logOut) {
        *logOut = [NSString stringWithFormat:@"Helper status: %d\n%@%@",
                   ret, stdoutLog.length ? [@"Standard output:\n" stringByAppendingFormat:@"%@\n", stdoutLog] : @"",
                   stderrLog.length ? [@"Standard error:\n" stringByAppendingFormat:@"%@\n", stderrLog] : @""];
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:@"ApplicationsChanged" object:nil];
    return ret;
}

- (int)installIpa:(NSString*)pathToIpa
{
    return [self installIpa:pathToIpa force:NO log:nil];
}

- (int)uninstallApp:(NSString*)appId
{
    if(!appId) return -200;

    NSString* udid = TSSimulatorUDID();
    if (udid)
    {
        int ret = [self simulatedUninstallWithId:appId udid:udid];
        [[NSNotificationCenter defaultCenter] postNotificationName:@"ApplicationsChanged" object:nil];
        return ret;
    }

    NSMutableArray* args = [NSMutableArray new];
    [args addObject:@"uninstall"];

    NSNumber* uninstallationMethodToUseNum = [trollStoreUserDefaults() objectForKey:@"uninstallationMethod"];
    int uninstallationMethodToUse = uninstallationMethodToUseNum ? uninstallationMethodToUseNum.intValue : 0;
    if(uninstallationMethodToUse == 1)
    {
        [args addObject:@"custom"];
    }
    else
    {
        [args addObject:@"installd"];
    }

    [args addObject:appId];

    int ret = spawnRoot(rootHelperPath(), args, nil, nil);
    [[NSNotificationCenter defaultCenter] postNotificationName:@"ApplicationsChanged" object:nil];
    return ret;
}

- (int)uninstallAppByPath:(NSString*)path
{
    if(!path) return -200;

    NSString* udid = TSSimulatorUDID();
    if (udid)
    {
        NSDictionary* info = [NSDictionary dictionaryWithContentsOfFile:[path stringByAppendingPathComponent:@"Info.plist"]];
        int ret = [self simulatedUninstallWithId:info[@"CFBundleIdentifier"] udid:udid];
        [[NSNotificationCenter defaultCenter] postNotificationName:@"ApplicationsChanged" object:nil];
        return ret;
    }

    NSMutableArray* args = [NSMutableArray new];
    [args addObject:@"uninstall-path"];

    NSNumber* uninstallationMethodToUseNum = [trollStoreUserDefaults() objectForKey:@"uninstallationMethod"];
    int uninstallationMethodToUse = uninstallationMethodToUseNum ? uninstallationMethodToUseNum.intValue : 0;
    if(uninstallationMethodToUse == 1)
    {
        [args addObject:@"custom"];
    }
    else
    {
        [args addObject:@"installd"];
    }

    [args addObject:path];

    int ret = spawnRoot(rootHelperPath(), args, nil, nil);
    [[NSNotificationCenter defaultCenter] postNotificationName:@"ApplicationsChanged" object:nil];
    return ret;
}

- (BOOL)openApplicationWithBundleID:(NSString *)appId
{
    return [[LSApplicationWorkspace defaultWorkspace] openApplicationWithBundleID:appId];
}

- (int)enableJITForBundleID:(NSString *)appId
{
    return spawnRoot(rootHelperPath(), @[@"enable-jit", appId], nil, nil);
}

- (int)changeAppRegistration:(NSString*)appPath toState:(NSString*)newState
{
    if(!appPath || !newState) return -200;
    return spawnRoot(rootHelperPath(), @[@"modify-registration", appPath, newState], nil, nil);
}

@end
