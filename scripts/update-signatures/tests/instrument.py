"""Restrict a disposable Sparkle source tree to its patched verification path."""

import os
from pathlib import Path

root = Path.cwd()
if (root != Path(os.environ["COPARE_TEST_ROOT"]) or not root.name.startswith("installer-test.")
        or root.parent != Path(__file__).resolve().parents[3] / "build"):
    raise SystemExit("Expected a private test directory")

source, = root.glob("Sparkle.??????")
installer = source / "Autoupdate/AppInstaller.m"
main = source / "Autoupdate/main.m"
for path in (installer, main):
    if path.resolve() != path or not path.is_file():
        raise SystemExit("Unexpected installer source path")

# Keep the real ivars, policy, verification, extraction and completion handler.
# Replace the installer inputs and terminal callbacks only.
text = installer.read_text()
header = text[:text.index("- (instancetype)initWithHostBundleIdentifier:")]
header = header.replace(" <NSXPCListenerDelegate, SUInstallerCommunicationProtocol, AgentConnectionDelegate>", "")
method = text[text.index("- (void)extractAndInstallUpdate SPU_OBJC_DIRECT"):
              text.index("- (void)clearUpdateDirectory SPU_OBJC_DIRECT")]
start = method.index("[self->_communicator handleMessageWithIdentifier:SPUInstallationStartedStage1")
end = method.index("                 }\n             }\n         }", start)
method = method[:start] + "exit(0);\n" + method[end:]
if "retrieveProcessIdentifier" in method or method.count("[CoPaReArchiveSeal ") != 2:
    raise SystemExit("Review the test entry point for this Sparkle revision")

driver = r'''
- (void)start
{
    NSString *root = NSFileManager.defaultManager.currentDirectoryPath;
    NSString *work = NSProcessInfo.processInfo.environment[@"COPARE_TEST_ROOT"];
    NSDictionary *input = [NSDictionary dictionaryWithContentsOfFile:[root stringByAppendingPathComponent:@"fixture.plist"]];
    NSBundle *bundle = [NSBundle bundleWithPath:[root stringByAppendingPathComponent:@"host/CoPaRe.app"]];
    if (input == nil || bundle == nil || ![root.stringByDeletingLastPathComponent isEqualToString:work]) exit(40);
    _host = [[SUHost alloc] initWithBundle:bundle];
    _downloadName = input[@"filename"];
    _updateDirectoryPath = root;
    _extractionDirectory = [root stringByAppendingPathComponent:@"extracted"];
    _installationType = input[@"kind"] ?: SPUInstallationTypeApplication;
    _signatures = [[SUSignatures alloc] initWithEd:input[@"signature"] dsa:nil];
    NSNumber *length = input[@"length"];
    _verifierInformation = [[SPUVerifierInformation alloc] initWithExpectedVersion:input[@"build"]
                                                         expectedContentLength:length.unsignedLongLongValue];
    signal(SIGPIPE, SIG_IGN);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ exit(42); });
    [self extractAndInstallUpdate];
}

- (void)unarchiverDidFailWithError:(NSError *)error SPU_OBJC_DIRECT
{
    fprintf(stderr, "%s\n", error.description.UTF8String);
    exit(error.code == SUUnarchivingError ? 12 : 10);
}

- (void)cleanupAndExitWithStatus:(int)status error:(NSError *)error
{
    fprintf(stderr, "%s\n", error.description.UTF8String);
    exit(11);
}
'''
installer.write_text(header + driver + method + "\n@end\n")
main.write_text('''#import "AppInstaller.h"
int main(void)
{
    @autoreleasepool {
        [[[AppInstaller alloc] init] start];
        dispatch_main();
    }
}
''')
print(source)
