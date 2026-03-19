//
//  FlappyBirdView.h
//  LidAngleSensor
//

#import <Cocoa/Cocoa.h>

@class LidAngleSensor;

@interface FlappyBirdView : NSView

@property (weak, nonatomic) LidAngleSensor *sensor;

- (void)tick;

@end
