#import <UIKit/UIKit.h>
@interface LIKPalette : NSObject
@property (nonatomic, strong, readonly) UIColor *background;
@property (nonatomic, strong, readonly) UIColor *foreground;
@property (nonatomic, strong, readonly) UIColor *accent;
- (instancetype)initWithBackground:(UIColor *)background foreground:(UIColor *)foreground accent:(UIColor *)accent;
+ (instancetype)lightPalette;
+ (instancetype)darkPalette;
@end
FOUNDATION_EXPORT UILabel *LIKLabel(NSString *text, UIFont *font, LIKPalette *palette);
FOUNDATION_EXPORT UIButton *LIKButton(NSString *title, LIKPalette *palette);
