//
//  FlappyBirdView.m
//  LidAngleSensor
//

#import "FlappyBirdView.h"
#import "LidAngleSensor.h"

// Game constants
static const CGFloat kBirdX           = 100.0;
static const CGFloat kBirdSize        = 30.0;
static const CGFloat kPipeWidth       = 60.0;
static const CGFloat kPipeGapBase     = 150.0;
static const CGFloat kPipeGapMin      = 100.0;
static const CGFloat kPipeSpeedBase   = 3.0;
static const CGFloat kPipeSpeedMax    = 5.5;
static const CGFloat kGroundHeight    = 60.0;
static const CGFloat kAngleMin        = 60.0;
static const CGFloat kAngleMax        = 115.0;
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

@interface Cloud : NSObject
@property (nonatomic) CGFloat x;
@property (nonatomic) CGFloat y;
@property (nonatomic) CGFloat width;
@property (nonatomic) CGFloat height;
@end

@implementation Cloud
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

// Wing flap animation
@property (nonatomic) CGFloat wingPhase;

// Death animation
@property (nonatomic) CGFloat deathBirdY;
@property (nonatomic) CGFloat deathVelocityY;
@property (nonatomic) CGFloat deathRotation;

// Score pop effect
@property (nonatomic) CGFloat scoreScale;

// Parallax cloud layers (back → front)
@property (nonatomic) NSMutableArray<Cloud *> *cloudsBack;
@property (nonatomic) NSMutableArray<Cloud *> *cloudsMid;
@property (nonatomic) NSMutableArray<Cloud *> *cloudsFront;

// Progressive difficulty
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
        [self initializeClouds:frame.size];
    }
    return self;
}

- (void)initializeClouds:(NSSize)size {
    _cloudsBack  = [NSMutableArray array];
    _cloudsMid   = [NSMutableArray array];
    _cloudsFront = [NSMutableArray array];

    CGFloat w = size.width;
    CGFloat h = size.height;

    // Back layer: large, slow, faint
    for (int i = 0; i < 4; i++) {
        Cloud *c = [[Cloud alloc] init];
        c.x = (CGFloat)arc4random_uniform((uint32_t)(w + 200));
        c.y = h * 0.65 + arc4random_uniform((uint32_t)(h * 0.25));
        c.width  = 90  + arc4random_uniform(50);
        c.height = 28  + arc4random_uniform(12);
        [_cloudsBack addObject:c];
    }

    // Mid layer
    for (int i = 0; i < 5; i++) {
        Cloud *c = [[Cloud alloc] init];
        c.x = (CGFloat)arc4random_uniform((uint32_t)(w + 200));
        c.y = h * 0.55 + arc4random_uniform((uint32_t)(h * 0.30));
        c.width  = 55  + arc4random_uniform(35);
        c.height = 20  + arc4random_uniform(10);
        [_cloudsMid addObject:c];
    }

    // Front layer: smaller, faster, more opaque
    for (int i = 0; i < 4; i++) {
        Cloud *c = [[Cloud alloc] init];
        c.x = (CGFloat)arc4random_uniform((uint32_t)(w + 200));
        c.y = h * 0.50 + arc4random_uniform((uint32_t)(h * 0.30));
        c.width  = 40  + arc4random_uniform(25);
        c.height = 14  + arc4random_uniform(8);
        [_cloudsFront addObject:c];
    }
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
    self.currentPipeSpeed = kPipeSpeedBase;
    self.scoreScale = 1.0;
    self.deathRotation = 0;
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

    // Wing flap runs always (keeps bird alive-looking)
    self.wingPhase += 0.25;
    if (self.wingPhase > 2 * M_PI) self.wingPhase -= 2 * M_PI;

    // Score pop decay
    if (self.scoreScale > 1.0) {
        self.scoreScale -= 0.05;
        if (self.scoreScale < 1.0) self.scoreScale = 1.0;
    }

    CGFloat viewH = self.bounds.size.height;
    CGFloat viewW = self.bounds.size.width;
    CGFloat playableHeight = viewH - kGroundHeight - kBirdSize;

    // Normalize angle → bird Y
    CGFloat normalized = (self.smoothedAngle - kAngleMin) / (kAngleMax - kAngleMin);
    normalized = fmax(0.0, fmin(1.0, normalized));
    CGFloat targetY = kGroundHeight + kBirdSize / 2.0 + normalized * playableHeight;

    // Clouds scroll always (gentle drift outside of gameplay)
    CGFloat cloudBase = (self.state == GameStatePlaying) ? self.currentPipeSpeed : kPipeSpeedBase * 0.5;
    [self updateCloudLayer:self.cloudsBack  speed:cloudBase * 0.3 viewWidth:viewW viewHeight:viewH];
    [self updateCloudLayer:self.cloudsMid   speed:cloudBase * 0.6 viewWidth:viewW viewHeight:viewH];
    [self updateCloudLayer:self.cloudsFront speed:cloudBase * 0.9 viewWidth:viewW viewHeight:viewH];

    // ---------- READY ----------
    if (self.state == GameStateReady) {
        self.birdY += (targetY - self.birdY) * 0.3;
        CGFloat delta = fabs(self.birdY - self.prevBirdY);
        if (delta > 2.0) {
            self.state = GameStatePlaying;
        }
        self.prevBirdY = self.birdY;
        [self setNeedsDisplay:YES];
        return;
    }

    // ---------- DYING ----------
    if (self.state == GameStateDying) {
        self.deathVelocityY -= 0.35;            // gravity
        self.deathBirdY    += self.deathVelocityY;
        self.deathRotation -= 0.15;              // tumble

        if (self.deathBirdY <= kGroundHeight + kBirdSize / 2.0) {
            self.deathBirdY = kGroundHeight + kBirdSize / 2.0;
            self.state = GameStateOver;
        }
        [self setNeedsDisplay:YES];
        return;
    }

    // ---------- OVER ----------
    if (self.state == GameStateOver) {
        [self setNeedsDisplay:YES];
        return;
    }

    // ---------- PLAYING ----------
    self.currentPipeSpeed = [self pipeSpeedForCurrentScore];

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
        p.x   = viewW + kPipeWidth;
        p.gap  = gap;
        CGFloat minGapY = kGroundHeight + gap / 2.0 + 30;
        CGFloat maxGapY = viewH - gap / 2.0 - 30;
        p.gapCenterY = minGapY + (arc4random_uniform(1000) / 1000.0) * (maxGapY - minGapY);
        p.scored = NO;
        [self.pipes addObject:p];
    }

    // Move pipes & score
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

    // Score pop trigger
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
    self.deathBirdY     = self.birdY;
    self.deathVelocityY = 5.0;   // upward burst
    self.deathRotation  = 0;
    if (self.score > self.bestScore) {
        self.bestScore = self.score;
    }
}

- (void)updateCloudLayer:(NSMutableArray<Cloud *> *)layer
                   speed:(CGFloat)speed
               viewWidth:(CGFloat)viewW
              viewHeight:(CGFloat)viewH {
    for (Cloud *c in layer) {
        c.x -= speed;
        if (c.x + c.width < 0) {
            c.x = viewW + arc4random_uniform(100);
            c.y = viewH * 0.50 + arc4random_uniform((uint32_t)(viewH * 0.35));
        }
    }
}

#pragma mark - Drawing

- (void)drawRect:(NSRect)dirtyRect {
    [super drawRect:dirtyRect];

    NSRect b = self.bounds;
    CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();

    // ── 1) Sky gradient ──
    CGFloat skyColors[] = { 0.3, 0.7, 1.0, 1.0,   0.1, 0.5, 0.9, 1.0 };
    CGGradientRef skyGrad = CGGradientCreateWithColorComponents(cs, skyColors, NULL, 2);
    CGContextDrawLinearGradient(ctx, skyGrad,
                                CGPointMake(0, b.size.height), CGPointMake(0, kGroundHeight), 0);
    CGGradientRelease(skyGrad);

    // ── 2) Parallax clouds (behind pipes) ──
    [self drawCloudLayer:self.cloudsBack  alpha:0.20 ctx:ctx];
    [self drawCloudLayer:self.cloudsMid   alpha:0.35 ctx:ctx];
    [self drawCloudLayer:self.cloudsFront alpha:0.50 ctx:ctx];

    // ── 3) Pipes with gradient shading ──
    for (Pipe *p in self.pipes) {
        CGFloat gap = p.gap;
        CGFloat lowerTop = p.gapCenterY - gap / 2.0;
        CGFloat upperBot = p.gapCenterY + gap / 2.0;

        // Lower pipe
        [self drawPipeBodyAtX:p.x fromY:kGroundHeight toY:lowerTop ctx:ctx cs:cs];
        [self drawPipeCapAtX:p.x y:lowerTop - 20 ctx:ctx];

        // Upper pipe
        [self drawPipeBodyAtX:p.x fromY:upperBot toY:b.size.height ctx:ctx cs:cs];
        [self drawPipeCapAtX:p.x y:upperBot ctx:ctx];
    }

    // ── 4) Ground ──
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

    // ── 5) Bird ──
    [self drawBirdInContext:ctx];

    // ── 6) Score HUD with pop effect ──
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

    // ── 7) MacBook HUD + subtitle (replaces plain angle text) ──
    [self drawMacBookHUD:ctx bounds:b shadow:shadow];

    // ── 8) State overlays ──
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

    CGColorSpaceRelease(cs);
}

#pragma mark - Drawing Helpers

- (void)drawBirdInContext:(CGContextRef)ctx {
    BOOL isDead = (self.state == GameStateDying || self.state == GameStateOver);

    CGFloat birdCX = kBirdX;
    CGFloat birdCY;
    CGFloat rotation;

    if (isDead) {
        birdCY   = (self.state == GameStateDying) ? self.deathBirdY
                                                   : (kGroundHeight + kBirdSize / 2.0);
        rotation = self.deathRotation;
    } else {
        birdCY   = self.birdY;
        CGFloat velocity = self.birdY - self.prevBirdY;
        rotation = atan2(velocity, 8.0);
    }

    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, birdCX, birdCY);
    CGContextRotateCTM(ctx, rotation);

    // Body (yellow)
    CGContextSetRGBFillColor(ctx, 1.0, 0.85, 0.0, 1.0);
    CGContextFillEllipseInRect(ctx, CGRectMake(-kBirdSize/2, -kBirdSize/2, kBirdSize, kBirdSize));

    // Wing (animated with sine wave)
    CGFloat wingY = -4 + sin(self.wingPhase) * 5.0;
    CGContextSetRGBFillColor(ctx, 1.0, 0.65, 0.0, 1.0);
    CGContextFillEllipseInRect(ctx, CGRectMake(-kBirdSize/2 - 2, wingY, 14, 8));

    // Eye (white circle)
    CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, 1.0);
    CGContextFillEllipseInRect(ctx, CGRectMake(2, 2, 10, 10));

    if (isDead) {
        // X-eyes
        CGContextSetRGBStrokeColor(ctx, 0.0, 0.0, 0.0, 1.0);
        CGContextSetLineWidth(ctx, 2.0);
        CGContextMoveToPoint(ctx, 4, 4);
        CGContextAddLineToPoint(ctx, 10, 10);
        CGContextMoveToPoint(ctx, 10, 4);
        CGContextAddLineToPoint(ctx, 4, 10);
        CGContextStrokePath(ctx);
    } else {
        // Normal pupil
        CGContextSetRGBFillColor(ctx, 0.0, 0.0, 0.0, 1.0);
        CGContextFillEllipseInRect(ctx, CGRectMake(6, 4, 5, 5));
    }

    // Beak (orange triangle)
    CGContextSetRGBFillColor(ctx, 1.0, 0.45, 0.0, 1.0);
    CGContextMoveToPoint(ctx, kBirdSize/2 - 2, 2);
    CGContextAddLineToPoint(ctx, kBirdSize/2 + 10, -2);
    CGContextAddLineToPoint(ctx, kBirdSize/2 - 2, -6);
    CGContextClosePath(ctx);
    CGContextFillPath(ctx);

    CGContextRestoreGState(ctx);
}

- (void)drawCloudLayer:(NSArray<Cloud *> *)layer alpha:(CGFloat)alpha ctx:(CGContextRef)ctx {
    CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, alpha);
    for (Cloud *c in layer) {
        // Three overlapping ellipses → fluffy cloud shape
        CGContextFillEllipseInRect(ctx, CGRectMake(c.x,                  c.y,                  c.width * 0.50, c.height));
        CGContextFillEllipseInRect(ctx, CGRectMake(c.x + c.width * 0.20, c.y + c.height * 0.25, c.width * 0.60, c.height));
        CGContextFillEllipseInRect(ctx, CGRectMake(c.x + c.width * 0.45, c.y - c.height * 0.05, c.width * 0.55, c.height * 0.85));
    }
}

- (void)drawPipeBodyAtX:(CGFloat)x fromY:(CGFloat)fromY toY:(CGFloat)toY
                    ctx:(CGContextRef)ctx cs:(CGColorSpaceRef)cs {
    CGFloat h = toY - fromY;
    if (h <= 0) return;

    CGContextSaveGState(ctx);
    CGContextClipToRect(ctx, CGRectMake(x, fromY, kPipeWidth, h));

    // Left-to-right gradient: highlight → base → shadow
    CGFloat colors[] = {
        0.30, 0.82, 0.30, 1.0,   // left highlight
        0.20, 0.70, 0.20, 1.0,   // middle
        0.13, 0.55, 0.13, 1.0    // right shadow
    };
    CGFloat locs[] = { 0.0, 0.3, 1.0 };
    CGGradientRef g = CGGradientCreateWithColorComponents(cs, colors, locs, 3);
    CGContextDrawLinearGradient(ctx, g,
                                CGPointMake(x, fromY), CGPointMake(x + kPipeWidth, fromY), 0);
    CGGradientRelease(g);
    CGContextRestoreGState(ctx);
}

- (void)drawPipeCapAtX:(CGFloat)x y:(CGFloat)y ctx:(CGContextRef)ctx {
    // Cap body
    [[NSColor colorWithRed:0.15 green:0.55 blue:0.15 alpha:1.0] setFill];
    NSRectFill(NSMakeRect(x - 4, y, kPipeWidth + 8, 20));
    // Left highlight strip (faux-3D)
    [[NSColor colorWithRed:0.25 green:0.65 blue:0.25 alpha:0.6] setFill];
    NSRectFillUsingOperation(NSMakeRect(x - 4, y, 5, 20), NSCompositingOperationSourceOver);
}

- (void)drawMacBookHUD:(CGContextRef)ctx bounds:(NSRect)b shadow:(NSShadow *)shadow {
    // Layout constants
    CGFloat baseWidth    = 44;
    CGFloat baseHeight   = 4;
    CGFloat lidLength    = 36;
    CGFloat lidThickness = 3;

    // Hinge sits at the right side (back of laptop, viewed from right)
    CGFloat hingeX = b.size.width - 18;
    CGFloat hingeY = kGroundHeight + 42;

    // ── Base (extends left from hinge) ──
    CGContextSetRGBFillColor(ctx, 0.65, 0.65, 0.68, 0.9);
    CGRect baseRect = CGRectMake(hingeX - baseWidth, hingeY - baseHeight, baseWidth, baseHeight);
    CGContextFillRect(ctx, baseRect);

    // ── Lid (rotates from hinge) ──
    CGFloat visualAngle = self.displayAngle > 0 ? self.displayAngle : 90.0;
    visualAngle = fmax(30, fmin(150, visualAngle));
    // Map: 0° → π (flat/closed), 90° → π/2 (vertical), 180° → 0 (fully back)
    CGFloat angleRad = (180.0 - visualAngle) * M_PI / 180.0;

    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, hingeX, hingeY);
    CGContextRotateCTM(ctx, angleRad);

    // Lid casing
    CGContextSetRGBFillColor(ctx, 0.70, 0.70, 0.73, 0.9);
    CGContextFillRect(ctx, CGRectMake(0, -lidThickness / 2.0, lidLength, lidThickness));

    // Screen inset (darker)
    CGContextSetRGBFillColor(ctx, 0.25, 0.25, 0.30, 0.85);
    CGContextFillRect(ctx, CGRectMake(3, -lidThickness / 2.0 + 0.5, lidLength - 6, lidThickness - 1));

    CGContextRestoreGState(ctx);

    // Hinge dot
    CGContextSetRGBFillColor(ctx, 0.50, 0.50, 0.52, 0.9);
    CGContextFillEllipseInRect(ctx, CGRectMake(hingeX - 2.5, hingeY - 2.5, 5, 5));

    // ── Angle readout ──
    CGFloat hudCenterX = hingeX - baseWidth / 2.0;
    NSDictionary *angleAttrs = @{
        NSFontAttributeName: [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightMedium],
        NSForegroundColorAttributeName: [NSColor colorWithWhite:1.0 alpha:0.8],
        NSShadowAttributeName: shadow
    };
    NSString *angleStr = [NSString stringWithFormat:@"%.1f°", self.displayAngle];
    NSSize angleSize = [angleStr sizeWithAttributes:angleAttrs];
    [angleStr drawAtPoint:NSMakePoint(hudCenterX - angleSize.width / 2.0, kGroundHeight + 18)
           withAttributes:angleAttrs];

    // ── "Controlled by MacBook Lid" subtitle ──
    NSDictionary *subAttrs = @{
        NSFontAttributeName: [NSFont systemFontOfSize:9 weight:NSFontWeightMedium],
        NSForegroundColorAttributeName: [NSColor colorWithWhite:1.0 alpha:0.55],
        NSShadowAttributeName: shadow
    };
    NSString *subtitle = @"Controlled by MacBook Lid";
    NSSize subSize = [subtitle sizeWithAttributes:subAttrs];
    [subtitle drawAtPoint:NSMakePoint(hudCenterX - subSize.width / 2.0, kGroundHeight + 5)
           withAttributes:subAttrs];
}

@end
