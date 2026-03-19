//
//  AppDelegate.m
//  LidAngleSensor
//
//  Created by Sam on 2025-09-06.
//

#import "AppDelegate.h"
#import "LidAngleSensor.h"
#import "FlappyBirdView.h"

@interface AppDelegate ()
@property (strong, nonatomic) LidAngleSensor *lidSensor;
@property (strong, nonatomic) FlappyBirdView *gameView;
@property (strong, nonatomic) NSTimer *updateTimer;
@end

@implementation AppDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)aNotification {
    [self createWindow];
    [self initializeLidSensor];
    [self startGameLoop];
}

- (void)applicationWillTerminate:(NSNotification *)aNotification {
    [self.updateTimer invalidate];
    [self.lidSensor stopLidAngleUpdates];
}

- (BOOL)applicationSupportsSecureRestorableState:(NSApplication *)app {
    return YES;
}

- (void)createWindow {
    NSRect windowFrame = NSMakeRect(100, 100, 450, 600);
    self.window = [[NSWindow alloc] initWithContentRect:windowFrame
                                              styleMask:NSWindowStyleMaskTitled |
                                                       NSWindowStyleMaskClosable |
                                                       NSWindowStyleMaskMiniaturizable
                                                backing:NSBackingStoreBuffered
                                                  defer:NO];

    [self.window setTitle:@"Flappy Lid"];
    [self.window center];

    self.gameView = [[FlappyBirdView alloc] initWithFrame:windowFrame];
    [self.window setContentView:self.gameView];
    [self.window makeKeyAndOrderFront:nil];
    [self.window makeFirstResponder:self.gameView];
}

- (void)initializeLidSensor {
    self.lidSensor = [[LidAngleSensor alloc] init];
    self.gameView.sensor = self.lidSensor;

    if (!self.lidSensor.isAvailable) {
        NSLog(@"[FlappyLid] Lid angle sensor not available — game will not respond to lid movement");
    }
}

- (void)startGameLoop {
    self.updateTimer = [NSTimer scheduledTimerWithTimeInterval:0.016
                                                       target:self
                                                     selector:@selector(gameTick)
                                                     userInfo:nil
                                                      repeats:YES];
}

- (void)gameTick {
    [self.gameView tick];
}

@end
