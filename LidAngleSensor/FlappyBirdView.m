//
//  FlappyBirdView.m
//  LidAngleSensor
//

#import "FlappyBirdView.h"
#import "LidAngleSensor.h"

// Game constants
static const CGFloat kBirdX         = 100.0;
static const CGFloat kBirdSize      = 30.0;
static const CGFloat kPipeWidth     = 60.0;
static const CGFloat kPipeGapBase   = 150.0;
static const CGFloat kPipeGapMin    = 100.0;
static const CGFloat kPipeSpeedBase = 3.0;
static const CGFloat kPipeSpeedMax  = 5.5;
static const CGFloat kGroundHeight  = 60.0;
static const CGFloat kAngleMin      = 60.0;
static const CGFloat kAngleMax      = 115.0;
static const NSTimeInterval kSpawnInterval = 1.6;

typedef NS_ENUM(NSInteger, GameState) {
    GameStateReady,
    GameStatePlaying,
    GameStateDying,
    GameStateOver
};

@interface Pipe : NSObject
@property (nonatomic) CGFloat x;
@property (nonatomic) CGFloat gapCenterY;
@property (nonatomic) CGFloat gap;
@property (nonatomic) BOOL scored;
@end

@implementation Pipe
@end

@interface FlappyBirdView ()
@property (nonatomic) GameState state;
@property (nonatomic) CGFloat birdY;
@property (nonatomic) CGFloat prevBirdY;
@property (nonatomic) CGFloat smoothedAngle;
@property (nonatomic) CGFloat displayAngle;
@property (nonatomic) NSInteger score;
@property (nonatomic) NSInteger bestScore;
@property (nonatomic) NSMutableArray<Pipe *> *pipes;
@property (nonatomic) NSTimeInterval timeSinceSpawn;
@property (nonatomic) CGFloat groundOffset;
@property (nonatomic) CGFloat wingPhase;
@property (nonatomic) CGFloat deathBirdY;
@property (nonatomic) CGFloat deathVelocityY;
@property (nonatomic) CGFloat deathRotation;
@property (nonatomic) CGFloat scoreScale;
@property (nonatomic) CGFloat currentPipeSpeed;
@end

@implementation FlappyBirdView

- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _state = GameStateReady;
        _birdY = frame.size.height / 2.0;
        _prevBirdY = _birdY;
        _smoothedAngle = 70.0;
        _displayAngle = 0.0;
        _score = 0;
        _bestScore = 0;
        _pipes = [NSMutableArray array];
        _timeSinceSpawn = 0;
        _groundOffset = 0;
        _wingPhase = 0;
        _scoreScale = 1.0;
        _currentPipeSpeed = kPipeSpeedBase;
    }
    return self;
}

- (BOOL)acceptsFirstResponder { return YES; }

- (void)keyDown:(NSEvent *)event {
    if (event.keyCode == 49 && self.state == GameStateOver) { // space
        [self resetGame];
    }
}

- (void)mouseDown:(NSEvent *)event {
    if (self.state == GameStateOver) {
        [self resetGame];
    }
}

- (void)resetGame {
    self.state = GameStateReady;
    self.score = 0;
    [self.pipes removeAllObjects];
    self.timeSinceSpawn = 0;
    self.birdY = self.bounds.size.height / 2.0;
    self.prevBirdY = self.birdY;
    self.scoreScale = 1.0;
    self.deathRotation = 0;
    self.currentPipeSpeed = kPipeSpeedBase;
}

#pragma mark - Difficulty

- (CGFloat)pipeGapForCurrentScore {
    CGFloat t = fmin(1.0, self.score / 15.0);
    return kPipeGapBase - t * (kPipeGapBase - kPipeGapMin);
}

- (CGFloat)pipeSpeedForCurrentScore {
    CGFloat t = fmin(1.0, self.score / 15.0);
    return kPipeSpeedBase + t * (kPipeSpeedMax - kPipeSpeedBase);
}

#pragma mark - Game Loop

- (void)tick {
    if (!self.sensor) return;

    double rawAngle = [self.sensor lidAngle];

    // Reject error readings
    if (rawAngle > 0) {
        self.smoothedAngle = 0.15 * rawAngle + 0.85 * self.smoothedAngle;
        self.displayAngle = rawAngle;
    }

    self.wingPhase += 0.25;
    if (self.wingPhase > 2 * M_PI) self.wingPhase -= 2 * M_PI;

    if (self.scoreScale > 1.0) {
        self.scoreScale -= 0.05;
        if (self.scoreScale < 1.0) self.scoreScale = 1.0;
    }

    CGFloat viewH = self.bounds.size.height;
    CGFloat viewW = self.bounds.size.width;
    CGFloat playableHeight = viewH - kGroundHeight - kBirdSize;

    // Normalize angle to 0-1
    CGFloat normalized = (self.smoothedAngle - kAngleMin) / (kAngleMax - kAngleMin);
    normalized = fmax(0.0, fmin(1.0, normalized));

    // Target Y (higher angle = higher bird - lid open lifts bird)
    CGFloat targetY = kGroundHeight + kBirdSize / 2.0 + normalized * playableHeight;

    if (self.state == GameStateReady) {
        // Detect movement to start
        self.birdY += (targetY - self.birdY) * 0.3;
        CGFloat delta = fabs(self.birdY - self.prevBirdY);
        if (delta > 2.0) {
            self.state = GameStatePlaying;
        }
        self.prevBirdY = self.birdY;
        [self setNeedsDisplay:YES];
        return;
    }

    if (self.state == GameStateDying) {
        self.deathVelocityY -= 0.35;
        self.deathBirdY += self.deathVelocityY;
        self.deathRotation -= 0.15;

        if (self.deathBirdY <= kGroundHeight + kBirdSize / 2.0) {
            self.deathBirdY = kGroundHeight + kBirdSize / 2.0;
            self.state = GameStateOver;
        }
        [self setNeedsDisplay:YES];
        return;
    }

    if (self.state == GameStateOver) {
        [self setNeedsDisplay:YES];
        return;
    }

    self.currentPipeSpeed = [self pipeSpeedForCurrentScore];

    // Playing
    self.prevBirdY = self.birdY;
    self.birdY += (targetY - self.birdY) * 0.3;

    // Scroll ground
    self.groundOffset -= self.currentPipeSpeed;
    if (self.groundOffset < -20) self.groundOffset += 20;

    // Spawn pipes
    self.timeSinceSpawn += 0.016;
    if (self.timeSinceSpawn >= kSpawnInterval) {
        self.timeSinceSpawn = 0;
        CGFloat gap = [self pipeGapForCurrentScore];

        Pipe *p = [[Pipe alloc] init];
        p.x = viewW + kPipeWidth;
        p.gap = gap;

        CGFloat minGapY = kGroundHeight + gap / 2.0 + 30;
        CGFloat maxGapY = viewH - gap / 2.0 - 30;
        p.gapCenterY = minGapY + (arc4random_uniform(1000) / 1000.0) * (maxGapY - minGapY);
        p.scored = NO;
        [self.pipes addObject:p];
    }

    // Move pipes and score
    NSMutableArray *toRemove = [NSMutableArray array];
    NSInteger prevScore = self.score;
    for (Pipe *p in self.pipes) {
        p.x -= self.currentPipeSpeed;
        if (!p.scored && p.x + kPipeWidth < kBirdX) {
            p.scored = YES;
            self.score++;
        }
        if (p.x + kPipeWidth < -10) {
            [toRemove addObject:p];
        }
    }
    [self.pipes removeObjectsInArray:toRemove];

    if (self.score > prevScore) {
        self.scoreScale = 1.5;
    }

    // Collision detection
    NSRect birdRect = NSMakeRect(kBirdX - kBirdSize / 2.0, self.birdY - kBirdSize / 2.0,
                                 kBirdSize, kBirdSize);

    // Ground / ceiling
    if (NSMinY(birdRect) <= kGroundHeight || NSMaxY(birdRect) >= viewH) {
        [self startDeathAnimation];
        [self setNeedsDisplay:YES];
        return;
    }

    // Pipes
    for (Pipe *p in self.pipes) {
        NSRect upper = NSMakeRect(p.x, p.gapCenterY + p.gap / 2.0,
                                  kPipeWidth, viewH - (p.gapCenterY + p.gap / 2.0));
        NSRect lower = NSMakeRect(p.x, 0,
                                  kPipeWidth, p.gapCenterY - p.gap / 2.0);
        if (NSIntersectsRect(birdRect, upper) || NSIntersectsRect(birdRect, lower)) {
            [self startDeathAnimation];
            [self setNeedsDisplay:YES];
            return;
        }
    }

    [self setNeedsDisplay:YES];
}

- (void)startDeathAnimation {
    self.state = GameStateDying;
    self.deathBirdY = self.birdY;
    self.deathVelocityY = 5.0;
    self.deathRotation = 0;
    if (self.score > self.bestScore) {
        self.bestScore = self.score;
    }
}

#pragma mark - Drawing

- (void)drawRect:(NSRect)dirtyRect {
    [super drawRect:dirtyRect];

    NSRect b = self.bounds;
    CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];

    // 1) Sky gradient
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat skyColors[] = { 0.3, 0.7, 1.0, 1.0,   0.1, 0.5, 0.9, 1.0 };
    CGGradientRef skyGrad = CGGradientCreateWithColorComponents(cs, skyColors, NULL, 2);
    CGContextDrawLinearGradient(ctx, skyGrad,
                                CGPointMake(0, b.size.height), CGPointMake(0, kGroundHeight),
                                0);
    CGGradientRelease(skyGrad);
    CGColorSpaceRelease(cs);

    // 2) Pipes
    for (Pipe *p in self.pipes) {
        CGFloat lowerTop = p.gapCenterY - p.gap / 2.0;
        CGFloat upperBot = p.gapCenterY + p.gap / 2.0;

        // Lower pipe body
        [[NSColor colorWithRed:0.2 green:0.7 blue:0.2 alpha:1.0] setFill];
        NSRectFill(NSMakeRect(p.x, kGroundHeight, kPipeWidth, lowerTop - kGroundHeight));
        // Lower pipe cap
        [[NSColor colorWithRed:0.15 green:0.55 blue:0.15 alpha:1.0] setFill];
        NSRectFill(NSMakeRect(p.x - 4, lowerTop - 20, kPipeWidth + 8, 20));

        // Upper pipe body
        [[NSColor colorWithRed:0.2 green:0.7 blue:0.2 alpha:1.0] setFill];
        NSRectFill(NSMakeRect(p.x, upperBot, kPipeWidth, b.size.height - upperBot));
        // Upper pipe cap
        [[NSColor colorWithRed:0.15 green:0.55 blue:0.15 alpha:1.0] setFill];
        NSRectFill(NSMakeRect(p.x - 4, upperBot, kPipeWidth + 8, 20));
    }

    // 3) Ground
    [[NSColor colorWithRed:0.55 green:0.35 blue:0.17 alpha:1.0] setFill];
    NSRectFill(NSMakeRect(0, 0, b.size.width, kGroundHeight));
    // Grass stripe
    [[NSColor colorWithRed:0.3 green:0.75 blue:0.2 alpha:1.0] setFill];
    NSRectFill(NSMakeRect(0, kGroundHeight - 6, b.size.width, 6));
    // Ground texture dashes
    [[NSColor colorWithRed:0.45 green:0.28 blue:0.12 alpha:1.0] setFill];
    for (CGFloat gx = self.groundOffset; gx < b.size.width; gx += 20) {
        NSRectFill(NSMakeRect(gx, 10, 10, 3));
        NSRectFill(NSMakeRect(gx + 10, 25, 10, 3));
    }

    // 4) Bird
    [self drawBirdInContext:ctx];

    // 5) Score HUD
    NSShadow *shadow = [[NSShadow alloc] init];
    shadow.shadowColor = [NSColor colorWithWhite:0.0 alpha:0.5];
    shadow.shadowOffset = NSMakeSize(2, -2);
    shadow.shadowBlurRadius = 3;

    CGFloat fontSize = 42 * self.scoreScale;
    NSDictionary *scoreAttrs = @{
        NSFontAttributeName: [NSFont boldSystemFontOfSize:fontSize],
        NSForegroundColorAttributeName: [NSColor whiteColor],
        NSShadowAttributeName: shadow
    };
    NSString *scoreStr = [NSString stringWithFormat:@"%ld", (long)self.score];
    NSSize scoreSize = [scoreStr sizeWithAttributes:scoreAttrs];
    [scoreStr drawAtPoint:NSMakePoint((b.size.width - scoreSize.width) / 2.0,
                                      b.size.height - 60 - (fontSize - 42) / 2.0)
           withAttributes:scoreAttrs];

    // 6) Lid angle overlay (bottom-right)
    NSDictionary *angleAttrs = @{
        NSFontAttributeName: [NSFont monospacedDigitSystemFontOfSize:13 weight:NSFontWeightMedium],
        NSForegroundColorAttributeName: [NSColor colorWithWhite:1.0 alpha:0.85],
        NSShadowAttributeName: shadow
    };
    NSString *angleStr = [NSString stringWithFormat:@"Lid: %.1f°", self.displayAngle];
    NSSize angleSize = [angleStr sizeWithAttributes:angleAttrs];
    [angleStr drawAtPoint:NSMakePoint(b.size.width - angleSize.width - 10, 10 + kGroundHeight)
           withAttributes:angleAttrs];

    // 7) State overlays
    if (self.state == GameStateReady) {
        NSDictionary *readyAttrs = @{
            NSFontAttributeName: [NSFont systemFontOfSize:22 weight:NSFontWeightSemibold],
            NSForegroundColorAttributeName: [NSColor whiteColor],
            NSShadowAttributeName: shadow
        };
        NSString *msg = @"Move your lid to fly!";
        NSSize msgSize = [msg sizeWithAttributes:readyAttrs];
        [msg drawAtPoint:NSMakePoint((b.size.width - msgSize.width) / 2.0,
                                     b.size.height / 2.0 - 50)
          withAttributes:readyAttrs];
    }

    if (self.state == GameStateOver) {
        // Dim overlay
        [[NSColor colorWithWhite:0.0 alpha:0.4] setFill];
        NSRectFillUsingOperation(b, NSCompositingOperationSourceOver);

        NSDictionary *overAttrs = @{
            NSFontAttributeName: [NSFont boldSystemFontOfSize:36],
            NSForegroundColorAttributeName: [NSColor whiteColor],
            NSShadowAttributeName: shadow
        };
        NSString *overMsg = @"Game Over";
        NSSize overSize = [overMsg sizeWithAttributes:overAttrs];
        [overMsg drawAtPoint:NSMakePoint((b.size.width - overSize.width) / 2.0,
                                          b.size.height / 2.0 + 20)
              withAttributes:overAttrs];

        NSDictionary *subAttrs = @{
            NSFontAttributeName: [NSFont systemFontOfSize:18],
            NSForegroundColorAttributeName: [NSColor colorWithWhite:1.0 alpha:0.9],
            NSShadowAttributeName: shadow
        };
        NSString *finalScore = [NSString stringWithFormat:@"Score: %ld   Best: %ld",
                                (long)self.score, (long)self.bestScore];
        NSSize fSize = [finalScore sizeWithAttributes:subAttrs];
        [finalScore drawAtPoint:NSMakePoint((b.size.width - fSize.width) / 2.0,
                                             b.size.height / 2.0 - 15)
                 withAttributes:subAttrs];

        NSString *restart = @"Click or press Space to restart";
        NSSize rSize = [restart sizeWithAttributes:subAttrs];
        [restart drawAtPoint:NSMakePoint((b.size.width - rSize.width) / 2.0,
                                          b.size.height / 2.0 - 50)
              withAttributes:subAttrs];
    }
}

- (void)drawBirdInContext:(CGContextRef)ctx {
    BOOL isDead = (self.state == GameStateDying || self.state == GameStateOver);

    CGFloat birdCX = kBirdX;
    CGFloat birdCY;
    CGFloat rotation;

    if (isDead) {
        birdCY = (self.state == GameStateDying) ? self.deathBirdY
                                                : (kGroundHeight + kBirdSize / 2.0);
        rotation = self.deathRotation;
    } else {
        birdCY = self.birdY;
        CGFloat velocity = self.birdY - self.prevBirdY;
        rotation = atan2(velocity, 8.0);
    }

    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, birdCX, birdCY);
    CGContextRotateCTM(ctx, rotation);

    // Body (yellow)
    CGContextSetRGBFillColor(ctx, 1.0, 0.85, 0.0, 1.0);
    CGContextFillEllipseInRect(ctx, CGRectMake(-kBirdSize / 2, -kBirdSize / 2, kBirdSize, kBirdSize));

    // Wing
    CGFloat wingY = -4 + sin(self.wingPhase) * 5.0;
    CGContextSetRGBFillColor(ctx, 1.0, 0.65, 0.0, 1.0);
    CGContextFillEllipseInRect(ctx, CGRectMake(-kBirdSize / 2 - 2, wingY, 14, 8));

    // Eye (white)
    CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, 1.0);
    CGContextFillEllipseInRect(ctx, CGRectMake(2, 2, 10, 10));

    if (isDead) {
        CGContextSetRGBStrokeColor(ctx, 0.0, 0.0, 0.0, 1.0);
        CGContextSetLineWidth(ctx, 2.0);
        CGContextMoveToPoint(ctx, 4, 4);
        CGContextAddLineToPoint(ctx, 10, 10);
        CGContextMoveToPoint(ctx, 10, 4);
        CGContextAddLineToPoint(ctx, 4, 10);
        CGContextStrokePath(ctx);
    } else {
        CGContextSetRGBFillColor(ctx, 0.0, 0.0, 0.0, 1.0);
        CGContextFillEllipseInRect(ctx, CGRectMake(6, 4, 5, 5));
    }

    // Beak (orange)
    CGContextSetRGBFillColor(ctx, 1.0, 0.45, 0.0, 1.0);
    CGContextMoveToPoint(ctx, kBirdSize / 2 - 2, 2);
    CGContextAddLineToPoint(ctx, kBirdSize / 2 + 10, -2);
    CGContextAddLineToPoint(ctx, kBirdSize / 2 - 2, -6);
    CGContextClosePath(ctx);
    CGContextFillPath(ctx);

    CGContextRestoreGState(ctx);
}

@end
