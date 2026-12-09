#import "LIKUI.h"
@implementation LIKPalette
- (instancetype)initWithBackground:(UIColor *)background foreground:(UIColor *)foreground accent:(UIColor *)accent {
    if ((self = [super init])) { _background = background; _foreground = foreground; _accent = accent; }
    return self;
}
+ (instancetype)lightPalette { return [[self alloc] initWithBackground:[UIColor whiteColor] foreground:[UIColor blackColor] accent:[UIColor colorWithRed:0.05 green:0.3 blue:0.7 alpha:1]]; }
+ (instancetype)darkPalette { return [[self alloc] initWithBackground:[UIColor colorWithWhite:0.12 alpha:1] foreground:[UIColor whiteColor] accent:[UIColor colorWithRed:0.45 green:0.75 blue:1 alpha:1]]; }
@end
UILabel *LIKLabel(NSString *text, UIFont *font, LIKPalette *palette) {
    UILabel *label = [UILabel new]; label.text = text; label.font = font; label.textColor = palette.foreground; label.numberOfLines = 0; return label;
}
UIButton *LIKButton(NSString *title, LIKPalette *palette) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem]; [button setTitle:title forState:UIControlStateNormal]; button.tintColor = palette.accent; return button;
}
