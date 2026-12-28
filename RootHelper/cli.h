#import <Foundation/Foundation.h>

// Translate public CLI arguments into the root helper's existing commands.
// A nil result means the command was handled or rejected, with status set.
NSArray<NSString *> *oneInstallerCLIArguments(NSArray<NSString *> *arguments, int *status);
void oneInstallerCLICleanup(void);
