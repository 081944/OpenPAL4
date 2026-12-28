// Standalone simulator app. Use the editor's private canvas, not a second
// implementation of hit testing. Only the touch coordinate is synthetic.
#import "../pad_editor.mm"
#include <cassert>
#include <cstdio>
#include <cstdlib>

@interface TestContact : NSObject
@property(nonatomic) CGPoint point;
@end
@implementation TestContact
- (CGPoint)locationInView:(UIView *)view { return _point; }
@end

static void CheckDrag(int mode, CGSize size) {
    PAL4PadCanvas *canvas = [[PAL4PadCanvas alloc] initWithFrame:CGRectMake(0,0,size.width,size.height)];
    canvas.mode = mode;
    canvas.buttons = Defaults(mode);
    Button key = Add(canvas.buttons,mode,@"f8",size);
    assert(key);
    const CGRect box = Frame(key,canvas.bounds);
    TestContact *finger = [TestContact new];
    UITouch *touch = (UITouch *)(id)finger;
    finger.point = CGPointMake(CGRectGetMidX(box)+7,CGRectGetMidY(box)-5);
    assert([canvas beginTrackingWithTouch:touch withEvent:nil]);
    assert(canvas.picked == key);
    finger.point = CGPointMake(.35*size.width+7,.4*size.height-5);
    assert([canvas continueTrackingWithTouch:touch withEvent:nil]);
    [canvas endTrackingWithTouch:touch withEvent:nil];
    assert(std::abs([key[@"x"] doubleValue]-.35) < 1e-6);
    assert(std::abs([key[@"y"] doubleValue]-.4) < 1e-6);

    Layout draft = [@{@"version":@1,@"1":Defaults(1),@"2":Defaults(2),@"3":Defaults(3)} mutableCopy];
    draft[Page(mode)] = canvas.buttons;
    assert(Save(draft));
    Button restored = [Load()[Page(mode)] lastObject];
    assert([restored isEqual:key]);

    assert([canvas beginTrackingWithTouch:touch withEvent:nil]);
    finger.point = CGPointMake(-40,size.height+40);
    assert([canvas continueTrackingWithTouch:touch withEvent:nil]);
    [canvas cancelTrackingWithEvent:nil];
    CGRect edge = Frame(key,canvas.bounds);
    assert(std::abs(CGRectGetMinX(edge)) < 1e-5);
    assert(std::abs(CGRectGetMaxY(edge)-size.height) < 1e-5);
    assert(![canvas beginTrackingWithTouch:touch withEvent:nil]);
}

@interface PadTestApp : UIResponder <UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@end
@implementation PadTestApp
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    for (int mode=1; mode<=3; ++mode) {
        CheckDrag(mode,CGSizeMake(960,720));
        CheckDrag(mode,CGSizeMake(640,360));
    }
    PAL4PadEditor *editor = [PAL4PadEditor new];
    [editor loadViewIfNeeded];
    [editor preview];
    PAL4PadCanvas *canvas = (PAL4PadCanvas *)editor.view.subviews.firstObject;
    assert(canvas.preview);
    UITouch *touch = (UITouch *)(id)[TestContact new];
    assert([canvas beginTrackingWithTouch:touch withEvent:nil]);
    [canvas endTrackingWithTouch:touch withEvent:nil];
    assert(!canvas.preview);
    std::puts("PAD_TRACKING_OK");
    std::fflush(stdout);
    std::exit(0);
}
@end

int main(int argc,char **argv) {
    @autoreleasepool {
        return UIApplicationMain(argc,argv,nil,NSStringFromClass(PadTestApp.class));
    }
}
