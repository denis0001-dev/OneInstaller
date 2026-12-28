@import Foundation;

@interface TSInstallationController : NSObject

+ (void)performAppInstallFromFile:(NSString*)pathToIPA forceInstall:(BOOL)force completion:(void (^)(int, NSString*))completion;
+ (void)presentAppInstallResult:(int)ret log:(NSString*)log fromFile:(NSString*)pathToIPA completion:(void (^)(BOOL, NSError*))completion;

+ (void)presentInstallationAlertIfEnabledForFile:(NSString*)pathToIPA isRemoteInstall:(BOOL)remoteInstall completion:(void (^)(BOOL, NSError*))completionBlock;

+ (void)handleAppInstallFromFile:(NSString*)pathToIPA forceInstall:(BOOL)force completion:(void (^)(BOOL, NSError*))completion;
+ (void)handleAppInstallFromFile:(NSString*)pathToIPA completion:(void (^)(BOOL, NSError*))completion;

+ (void)handleAppInstallFromRemoteURL:(NSURL*)remoteURL completion:(void (^)(BOOL, NSError*))completion;
+ (void)cancelDownload;

// Simulator-only: give the IPA a fresh random bundle id, then run the exact
// real-install flow (details alert -> Installing -> stored install).
+ (void)handleSimulatedInstallFromFile:(NSString*)pathToIPA;

// Simulator-only one-tap install: generates a throwaway IPA and runs the
// normal confirmation flow. No file picker.
+ (void)simulateInstall;

+ (void)installLdid;

@end
