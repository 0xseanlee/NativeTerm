// SPDX-License-Identifier: GPL-3.0-only
#import <UIKit/UIKit.h>
#import "ProbeEngine.h"
#import "NativeTerm-Swift.h"
#import "ISHUI/BarButton.m"
#import "ISHUI/ArrowBarButton.m"

@interface ProbeViewController : UIViewController
@property (nonatomic, strong) UITextView *output;
@end

@implementation ProbeViewController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;
    self.output = [UITextView new];
    self.output.translatesAutoresizingMaskIntoConstraints = NO;
    self.output.editable = NO;
    self.output.backgroundColor = UIColor.blackColor;
    self.output.textColor = UIColor.whiteColor;
    self.output.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];
    self.output.accessibilityLabel = @"NativeTerm guest output";
    [self.view addSubview:self.output];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.output.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:8],
        [self.output.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-8],
        [self.output.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [self.output.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
    ]];

    // The embedded kernel has one process-wide root and PID table.
    static BOOL started;
    if (started) {
        return;
    }
    started = YES;

    ProbeReporter report = ^(NSString *message) {
        NSLog(@"%@", message);
        dispatch_async(dispatch_get_main_queue(), ^{
            NSString *text = [self.output.text stringByAppendingFormat:@"%@\n", message];
            // Only a bounded preview is rendered. Raw stream bytes are saved by the engine.
            if (text.length > 16000) {
                NSRange start = [text rangeOfComposedCharacterSequenceAtIndex:text.length - 16000];
                text = [text substringFromIndex:NSMaxRange(start)];
            }
            self.output.text = text;
            [self.output scrollRangeToVisible:NSMakeRange(text.length, 0)];
        });
    };
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        @autoreleasepool {
            NSFileManager *files = NSFileManager.defaultManager;
            NSURL *documents = [files URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
            NSURL *evidence = [documents URLByAppendingPathComponent:@"Probes" isDirectory:YES];
            NSDictionary<NSString *, NSString *> *environment = NSProcessInfo.processInfo.environment;
            NSUUID *probeID = [[NSUUID alloc] initWithUUIDString:environment[@"NATIVETERM_PROBE_ID"] ?: @""];
            evidence = [evidence URLByAppendingPathComponent:(probeID ?: NSUUID.UUID).UUIDString isDirectory:YES];
            NSError *error = nil;
            if (![files createDirectoryAtURL:evidence withIntermediateDirectories:YES attributes:nil error:&error]) {
                report(error.localizedDescription);
                return;
            }
            report(@"NativeTerm · ARM64 Linux PoC");
            report([@"[host] Documents/Probes/" stringByAppendingString:evidence.lastPathComponent]);
            NSArray<NSString *> *arguments = NSProcessInfo.processInfo.arguments;
            if ([arguments containsObject:@"--session-regression"]) {
                RunTerminalSessionRegression(evidence, report);
            } else {
                RunLinuxProbe(evidence, [arguments containsObject:@"--packages"],
                             [arguments containsObject:@"--stability"], report);
            }
        }
    });
}
@end

@interface ProbeSceneDelegate : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation ProbeSceneDelegate
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session
       options:(UISceneConnectionOptions *)options {
    if (![scene isKindOfClass:UIWindowScene.class]) {
        return;
    }
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    NSArray<NSString *> *arguments = NSProcessInfo.processInfo.arguments;
    BOOL probe = [arguments containsObject:@"--smoke"] ||
                 [arguments containsObject:@"--packages"] ||
                 [arguments containsObject:@"--stability"] ||
                 [arguments containsObject:@"--session-regression"];
    self.window.rootViewController = probe ? [ProbeViewController new] : [NativeTerminalViewController new];
    [self.window makeKeyAndVisible];
}
@end

@interface ProbeAppDelegate : UIResponder <UIApplicationDelegate>
@end

@implementation ProbeAppDelegate
- (UISceneConfiguration *)application:(UIApplication *)application
    configurationForConnectingSceneSession:(UISceneSession *)session
    options:(UISceneConnectionOptions *)options {
    UISceneConfiguration *configuration = [[UISceneConfiguration alloc]
        initWithName:nil sessionRole:session.role];
    configuration.delegateClass = ProbeSceneDelegate.class;
    return configuration;
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(ProbeAppDelegate.class));
    }
}
