#import <UIKit/UIKit.h>
#import "KZMetalViewController.h"
#include <thread>
#include <string>
#include <cstdio>
#include <cstring>
#include <unistd.h>

extern "C" int kz_desktop_main(int argc, char** argv);

static void kz_start_filtered_logger(NSString *logPath) {
    int pfd[2];
    if (pipe(pfd) != 0) return;
    dup2(pfd[1], STDOUT_FILENO);
    dup2(pfd[1], STDERR_FILENO);
    close(pfd[1]);
    setvbuf(stdout, NULL, _IOFBF, 16384);
    setvbuf(stderr, NULL, _IOFBF, 16384);

    std::string path = logPath.UTF8String;
    int rfd = pfd[0];
    std::thread([rfd, path]() {
        FILE *out = fopen(path.c_str(), "w");
        if (!out) { close(rfd); return; }
        setvbuf(out, NULL, _IOLBF, 0);
        fprintf(out, "[kz-ios] filtered log started (only key events, input, GPU & errors)\n");
        FILE *in = fdopen(rfd, "r");
        char line[1024];
        while (in && fgets(line, sizeof(line), in)) {
            if (strncmp(line, "[WAIT]", 6) == 0 ||
                strncmp(line, "[WAKE]", 6) == 0 ||
                strncmp(line, "[cellSpurs]", 11) == 0 ||
                strncmp(line, "[spu-put]", 9) == 0 ||
                strncmp(line, "[spu-ovl]", 9) == 0 ||
                strncmp(line, "[spu_workload]", 14) == 0 ||
                strncmp(line, "[LWM-", 5) == 0 ||
                strncmp(line, "[mfc-list]", 10) == 0 ||
                strncmp(line, "[spurs-pm]", 10) == 0 ||
                strncmp(line, "[spu-int]", 9) == 0 ||
                strncmp(line, "[spu-smc]", 9) == 0 ||
                strncmp(line, "[rwh]", 5) == 0 ||
                strncmp(line, "[kz-ios-pad]", 12) == 0 ||
                strncmp(line, "[FIFOSTEP]", 10) == 0 ||
                strncmp(line, "[FIFODUMP]", 10) == 0 ||
                strncmp(line, "0x01540", 7) == 0 ||
                strncmp(line, "0x01548:", 8) == 0) {
                continue;
            }
            fputs(line, out);
        }
        if (in) fclose(in);
        fclose(out);
    }).detach();
}

static void kz_start_game_on_vc(KZMetalViewController *rootVC) {
    static bool s_started = false;
    if (s_started) return;
    s_started = true;

    NSArray<NSString *> *paths = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    NSString *docsDir = paths.firstObject;
    kz_start_filtered_logger([docsDir stringByAppendingPathComponent:@"kz1hd_ios.log"]);

    NSString *usrDir  = [docsDir stringByAppendingPathComponent:@"PS3_GAME/USRDIR"];
    NSString *eboot   = [usrDir stringByAppendingPathComponent:@"EBOOT.elf"];
    NSString *psarc   = [usrDir stringByAppendingPathComponent:@"data_ps3.psarc"];

    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:usrDir withIntermediateDirectories:YES attributes:nil error:nil];

    NSString *bundledGame = [[[NSBundle mainBundle] bundlePath] stringByAppendingPathComponent:@"PS3_GAME"];
    NSString *bundledUsr  = [bundledGame stringByAppendingPathComponent:@"USRDIR"];
    if ((![fm fileExistsAtPath:eboot] || ![fm fileExistsAtPath:psarc]) && [fm fileExistsAtPath:bundledUsr]) {
        NSDirectoryEnumerator *en = [fm enumeratorAtPath:bundledGame];
        NSString *rel = nil;
        while ((rel = [en nextObject])) {
            NSString *srcItem = [bundledGame stringByAppendingPathComponent:rel];
            NSString *dstItem = [[docsDir stringByAppendingPathComponent:@"PS3_GAME"] stringByAppendingPathComponent:rel];
            BOOL isDir = NO;
            [fm fileExistsAtPath:srcItem isDirectory:&isDir];
            if (isDir) {
                [fm createDirectoryAtPath:dstItem withIntermediateDirectories:YES attributes:nil error:nil];
            } else if (![fm fileExistsAtPath:dstItem]) {
                [fm copyItemAtPath:srcItem toPath:dstItem error:nil];
            }
        }
    }

    if (![fm fileExistsAtPath:eboot] || ![fm fileExistsAtPath:psarc]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [rootVC showMissingFilesAlert:docsDir];
        });
        return;
    }

    setenv("PS3_VFS_ROOT", docsDir.UTF8String, 1);
    setenv("KZ_GAME", [docsDir stringByAppendingPathComponent:@"PS3_GAME"].UTF8String, 1);
    setenv("KZ_EBOOT", eboot.UTF8String, 1);
    chdir(docsDir.UTF8String);

    std::string ebootPath = eboot.UTF8String;
    std::thread([ebootPath]() {
        char arg0[] = "KZ1HD";
        std::string arg1 = ebootPath;
        char *argv[] = { arg0, arg1.data(), nullptr };
        kz_desktop_main(2, argv);
    }).detach();
}

@interface KZSceneDelegate : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) KZMetalViewController *rootVC;
@end

@implementation KZSceneDelegate
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)connectionOptions {
    if (![scene isKindOfClass:[UIWindowScene class]]) return;
    UIWindowScene *winScene = (UIWindowScene *)scene;
    self.window = [[UIWindow alloc] initWithWindowScene:winScene];
    self.rootVC = [[KZMetalViewController alloc] init];
    self.window.rootViewController = self.rootVC;
    [self.window makeKeyAndVisible];
    kz_start_game_on_vc(self.rootVC);
}
@end

@interface KZAppDelegate : UIResponder <UIApplicationDelegate>
@end

@implementation KZAppDelegate
- (UISceneConfiguration *)application:(UIApplication *)application configurationForConnectingSceneSession:(UISceneSession *)connectingSceneSession options:(UISceneConnectionOptions *)options {
    UISceneConfiguration *cfg = [[UISceneConfiguration alloc] initWithName:@"Default Configuration" sessionRole:connectingSceneSession.role];
    cfg.delegateClass = [KZSceneDelegate class];
    return cfg;
}
@end

#undef main
int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([KZAppDelegate class]));
    }
}
