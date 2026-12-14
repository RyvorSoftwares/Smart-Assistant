#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import "LIKCore.h"
#import "LIKNetwork.h"
#import "LIKSecrets.h"
#import "SAOffline.h"

static NSString * const BundleID = @"uk.co.ryvor.smartassistant";
static UIColor *BG(void) { return [UIColor colorWithRed:0.07 green:0.09 blue:0.13 alpha:1]; }
static UIColor *Panel(void) { return [UIColor colorWithRed:0.13 green:0.16 blue:0.21 alpha:1]; }
static UIColor *Accent(void) { return [UIColor colorWithRed:0.27 green:0.62 blue:0.92 alpha:1]; }

@interface AssistantController : UIViewController <AVAudioRecorderDelegate, UITextFieldDelegate>
@property (nonatomic,strong) LIKPreferences *prefs;
@property (nonatomic,strong) LIKKeychain *secrets;
@property (nonatomic,strong) id<LIKCancellable> request;
@property (nonatomic,strong) AVAudioRecorder *recorder;
@property (nonatomic,strong) AVAudioPlayer *player;
@property (nonatomic,strong) AVSpeechSynthesizer *synth;
@property (nonatomic,strong) NSURL *recordingURL;
@property (nonatomic,strong) UILabel *clockLabel;
@property (nonatomic,strong) UILabel *statusLabel;
@property (nonatomic,strong) UILabel *responseLabel;
@property (nonatomic,strong) UILabel *transcriptLabel;
@property (nonatomic,strong) UIButton *mic;
@property (nonatomic,strong) UITextField *field;
@property (nonatomic,strong) UIStackView *devices;
@property (nonatomic,strong) NSTimer *clockTimer;
@property (nonatomic) BOOL busy;
@property (nonatomic,strong) SAWorker *offlineWorker;
@property (nonatomic,strong) dispatch_queue_t offlineQueue;
@property (nonatomic,strong) UIButton *modeButton;
@property (nonatomic) NSUInteger generation;
@end

@implementation AssistantController
- (UILabel *)label:(NSString *)text size:(CGFloat)size {
    UILabel *l = [UILabel new]; l.text = text; l.font = [UIFont systemFontOfSize:size];
    l.textColor = [UIColor whiteColor]; l.numberOfLines = 0;
    return l;
}
- (UIButton *)button:(NSString *)text action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:text forState:UIControlStateNormal]; [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont boldSystemFontOfSize:19]; b.backgroundColor = Panel();
    b.layer.cornerRadius = 12; b.contentEdgeInsets = UIEdgeInsetsMake(12,16,12,16);
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [b.heightAnchor constraintGreaterThanOrEqualToConstant:50].active = YES;
    return b;
}
- (UIStackView *)stack:(NSArray *)views vertical:(BOOL)vertical {
    UIStackView *s = [[UIStackView alloc] initWithArrangedSubviews:views];
    s.axis = vertical ? UILayoutConstraintAxisVertical : UILayoutConstraintAxisHorizontal;
    s.alignment = UIStackViewAlignmentFill; s.spacing = 14;
    return s;
}
- (void)viewDidLoad {
    [super viewDidLoad]; self.view.backgroundColor = BG();
    self.prefs = [[LIKPreferences alloc] initWithDefaults:[NSUserDefaults standardUserDefaults] namespace:@"assistant"];
    self.secrets = [[LIKKeychain alloc] initWithService:BundleID];
    self.synth = [AVSpeechSynthesizer new];
    self.offlineQueue=dispatch_queue_create("uk.co.ryvor.smartassistant.offline", DISPATCH_QUEUE_SERIAL);
    [[UIApplication sharedApplication] registerUserNotificationSettings:[UIUserNotificationSettings settingsForTypes:UIUserNotificationTypeAlert|UIUserNotificationTypeSound categories:nil]];
    self.clockLabel = [self label:@"" size:54];
    self.statusLabel = [self label:@"Ready — automatic offline fallback." size:17];
    self.statusLabel.textColor = Accent();
    self.transcriptLabel = [self label:@"" size:19];
    self.responseLabel = [self label:@"How can I help?" size:28];
    self.mic = [self button:@"Tap to speak" action:@selector(micTapped)];
    self.mic.backgroundColor = Accent();
    self.field = [UITextField new]; self.field.borderStyle = UITextBorderStyleRoundedRect;
    self.field.placeholder = @"Type a question or command"; self.field.returnKeyType = UIReturnKeySend;
    self.field.delegate = self; self.field.autocorrectionType = UITextAutocorrectionTypeDefault;
    UIButton *send = [self button:@"Send" action:@selector(sendText)];
    UIStackView *input = [self stack:@[self.field,send] vertical:NO];
    [self.field setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    UIButton *settings = [self button:@"Settings" action:@selector(settings)];
    UIButton *refresh = [self button:@"Refresh home" action:@selector(refresh)];
    self.modeButton=[self button:[self modeTitle] action:@selector(modeSettings)];
    UIStackView *header = [self stack:@[settings,refresh,self.modeButton] vertical:NO]; header.distribution = UIStackViewDistributionFillEqually;
    self.devices = [self stack:@[[self label:@"No devices loaded" size:19]] vertical:YES];
    UIStackView *root = [self stack:@[self.clockLabel,[self label:@"SMART ASSISTANT" size:20],header,self.statusLabel,self.transcriptLabel,self.responseLabel,self.mic,input,[self label:@"HOME" size:24],self.devices] vertical:YES];
    UIScrollView *scroll = [UIScrollView new]; scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    [self.view addSubview:scroll]; root.translatesAutoresizingMaskIntoConstraints = NO; [scroll addSubview:root];
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.topLayoutGuide.bottomAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.bottomLayoutGuide.topAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [root.topAnchor constraintEqualToAnchor:scroll.topAnchor constant:22],
        [root.bottomAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:-24],
        [root.leadingAnchor constraintEqualToAnchor:scroll.leadingAnchor constant:28],
        [root.trailingAnchor constraintEqualToAnchor:scroll.trailingAnchor constant:-28],
        [root.widthAnchor constraintEqualToAnchor:scroll.widthAnchor constant:-56]
    ]];
    [self tick]; self.clockTimer = [NSTimer scheduledTimerWithTimeInterval:1 target:self selector:@selector(tick) userInfo:nil repeats:YES];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(background) name:UIApplicationDidEnterBackgroundNotification object:nil];
    if ([self.prefs objectForKey:@"origin"] && ![[self mode] isEqual:@"standalone"]) [self refresh];
}
- (void)tick {
    static NSDateFormatter *formatter;
    if (!formatter) { formatter = [NSDateFormatter new]; formatter.timeStyle = NSDateFormatterShortStyle; formatter.dateStyle = NSDateFormatterMediumStyle; }
    self.clockLabel.text = [formatter stringFromDate:[NSDate date]];
    if([SAOffline consumeExpiredTimer:[NSUserDefaults standardUserDefaults] now:[NSDate date]]) {
        if([UIApplication sharedApplication].applicationState==UIApplicationStateActive){self.statusLabel.text=@"Local timer finished";self.responseLabel.text=@"Your timer is finished.";if(!self.busy&&!self.recorder)[self playReply:self.responseLabel.text audio:nil];}
    }
}
- (void)background {
    [self.offlineWorker cancel]; self.offlineWorker=nil;
    [self abortRecording]; [self.request cancel]; self.request = nil; self.generation++;
    self.busy = NO; [self.player stop]; [self.synth stopSpeakingAtBoundary:AVSpeechBoundaryImmediate];
    [[AVAudioSession sharedInstance] setActive:NO error:nil];
    self.statusLabel.text = @"Ready — refresh to reconnect.";
}
- (void)abortRecording {
    self.recorder.delegate = nil; [self.recorder stop]; self.recorder = nil;
    if (self.recordingURL) [[NSFileManager defaultManager] removeItemAtURL:self.recordingURL error:nil];
    self.recordingURL = nil;
    [self.mic setTitle:@"Tap to speak" forState:UIControlStateNormal];
}
- (void)settings {
    if (self.busy || self.recorder) return;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Local assistant" message:@"Enter your gateway origin and pairing token. HTTPS is recommended. HTTP sends audio and the token unencrypted; only use a trusted isolated LAN." preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *f){f.placeholder=@"https://assistant.home"; f.text=[self.prefs objectForKey:@"origin"]; f.keyboardType=UIKeyboardTypeURL; f.autocapitalizationType=UITextAutocapitalizationTypeNone; f.autocorrectionType=UITextAutocorrectionTypeNo;}];
    [a addTextFieldWithConfigurationHandler:^(UITextField *f){f.placeholder=@"Pairing token (leave blank to keep)"; f.secureTextEntry=YES; f.autocapitalizationType=UITextAutocapitalizationTypeNone; f.autocorrectionType=UITextAutocorrectionTypeNo;}];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    for (NSNumber *allow in @[@NO,@YES]) {
        BOOL http = allow.boolValue;
        [a addAction:[UIAlertAction actionWithTitle:http?@"Save, allow LAN HTTP":@"Save HTTPS only" style:http?UIAlertActionStyleDestructive:UIAlertActionStyleDefault handler:^(UIAlertAction *action){
            NSString *value=[a.textFields[0].text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            NSURLComponents *u=[NSURLComponents componentsWithString:value];
            NSString *scheme=u.scheme.lowercaseString;
            if (!u.host.length || u.user || u.password || u.query || u.fragment || (u.path.length && ![u.path isEqualToString:@"/"]) || (![scheme isEqualToString:@"https"] && !(http && [scheme isEqualToString:@"http"]))) {
                self.statusLabel.text=@"Invalid gateway origin. Open settings to try again."; return;
            }
            NSString *token=a.textFields[1].text;
            if (token.length && (token.length < 32 || [token rangeOfCharacterFromSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].location != NSNotFound)) {self.statusLabel.text=@"Invalid pairing token.";return;}
            if (token.length && [self.secrets saveData:[token dataUsingEncoding:NSUTF8StringEncoding] forKey:@"gateway"] != errSecSuccess) {self.statusLabel.text=@"Could not save token securely.";return;}
            if ([value hasSuffix:@"/"]) value=[value substringToIndex:value.length-1];
            if (!token.length && ![[self.prefs objectForKey:@"origin"] isEqual:value]) {self.statusLabel.text=@"Enter a pairing token when changing gateway.";return;}
            [self.prefs setObject:value forKey:@"origin"]; [self.prefs setObject:@(http) forKey:@"allowHTTP"];
            [self refresh];
        }]];
    }
    [a addAction:[UIAlertAction actionWithTitle:@"Forget pairing" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action){
        [self.secrets removeDataForKey:@"gateway"]; [self.prefs setObject:nil forKey:@"origin"]; [self.prefs setObject:@NO forKey:@"allowHTTP"]; [self showDevices:@[]]; self.statusLabel.text=@"Pairing cleared.";
    }]];
    [self presentViewController:a animated:YES completion:nil];
}
- (NSURLRequest *)requestFor:(NSString *)path body:(NSDictionary *)body {
    NSString *origin=[self.prefs objectForKey:@"origin"]; if (!origin.length) return nil;
    NSData *secret=[self.secrets dataForKey:@"gateway" status:NULL];
    NSString *token=[[NSString alloc] initWithData:secret ?: [NSData data] encoding:NSUTF8StringEncoding];
    if (!token.length) return nil;
    NSURL *url=[NSURL URLWithString:[origin stringByAppendingString:path]]; if (!url) return nil;
    NSMutableURLRequest *r=[NSMutableURLRequest requestWithURL:url];
    [r setValue:[@"Bearer " stringByAppendingString:token] forHTTPHeaderField:@"Authorization"];
    if (body) { r.HTTPMethod=@"POST"; [r setValue:@"application/json" forHTTPHeaderField:@"Content-Type"]; r.HTTPBody=[NSJSONSerialization dataWithJSONObject:body options:0 error:nil]; if(!r.HTTPBody) return nil; }
    return r;
}
- (void)finish:(NSString *)message {
    self.busy=NO; self.request=nil; self.statusLabel.text=message;
}
- (void)submit:(NSDictionary *)body {
    if (self.busy || self.recorder) return;
    NSString *kind=body[@"kind"];
    BOOL allowOffline=![[self mode] isEqual:@"server"];
    if(allowOffline && [kind isEqual:@"text"] && [self answerCommand:body[@"text"]]) return;
    if([[self mode] isEqual:@"standalone"]) { [self offlineBody:body reason:@"Standalone mode"];return; }
    NSURLRequest *r=[self requestFor:@"/jobs" body:body];
    if (!r) {
        if(allowOffline)[self offlineBody:body reason:@"No gateway paired"];
        else self.statusLabel.text=@"Pair the local gateway in Settings first.";
        return;
    }
    [self.player stop]; [self.synth stopSpeakingAtBoundary:AVSpeechBoundaryImmediate];
    self.busy=YES; self.statusLabel.text=@"Contacting local assistant…";
    NSUInteger g=++self.generation;
    LIKHTTPClient *c=[[LIKHTTPClient alloc] initWithAllowsInsecureHTTP:[[self.prefs objectForKey:@"allowHTTP"] boolValue]];
    self.request=[c sendRequest:r completion:^(id json, NSInteger status, NSError *error){
        if (g!=self.generation) return;
        NSString *key=[json isKindOfClass:[NSDictionary class]] ? json[@"job"] : nil;
        if (error || ![key isKindOfClass:[NSString class]] || key.length!=32 || [key rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"] invertedSet]].location!=NSNotFound) {
            [self finish:@"Gateway unavailable or pairing rejected."];
            if(allowOffline)[self offlineBody:body reason:@"Gateway unavailable"];
            return;
        }
        self.statusLabel.text=@"Processing locally…";
        [self poll:key generation:g deadline:[NSDate dateWithTimeIntervalSinceNow:180]];
    }];
}
- (void)poll:(NSString *)key generation:(NSUInteger)g deadline:(NSDate *)deadline {
    if (g!=self.generation) return;
    if ([deadline timeIntervalSinceNow]<=0) { [self finish:@"Local operation timed out. A submitted home action may still complete."];return; }
    NSURLRequest *r=[self requestFor:[@"/jobs/" stringByAppendingString:key] body:nil];
    if (!r) { [self finish:@"Pairing unavailable."]; return; }
    LIKHTTPClient *c=[[LIKHTTPClient alloc] initWithAllowsInsecureHTTP:[[self.prefs objectForKey:@"allowHTTP"] boolValue]];
    self.request=[c sendRequest:r completion:^(id json, NSInteger status, NSError *error){
        if(g!=self.generation) return;
        if(error || ![json isKindOfClass:[NSDictionary class]]) { [self finish:@"Connection interrupted; refresh to check home state."];return; }
        if([json[@"status"] isEqual:@"pending"]) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0*NSEC_PER_SEC)), dispatch_get_main_queue(), ^{[self poll:key generation:g deadline:deadline];});return;
        }
        NSDictionary *result=json[@"result"];
        if(![json[@"status"] isEqual:@"done"] || ![result isKindOfClass:[NSDictionary class]]) { [self finish:@"Local operation failed. Check gateway and model configuration."];return; }
        [self finish:@"Local assistant ready"];
        if([result[@"devices"] isKindOfClass:[NSArray class]]) [self showDevices:result[@"devices"]];
        if([result[@"transcript"] isKindOfClass:[NSString class]]) self.transcriptLabel.text=result[@"transcript"];
        if([result[@"reply"] isKindOfClass:[NSString class]]) {
            self.responseLabel.text=result[@"reply"];
            [self playReply:result[@"reply"] audio:result[@"audio"]];
        }
    }];
}
- (void)playReply:(NSString *)reply audio:(id)audio {
    AVAudioSession *session=[AVAudioSession sharedInstance];
    [session setCategory:AVAudioSessionCategoryPlayback error:nil]; [session setActive:YES error:nil];
    if([audio isKindOfClass:[NSString class]] && [audio length]<1400000) {
        NSData *data=[[NSData alloc] initWithBase64EncodedString:audio options:0];
        if(data.length) {
            self.player=[[AVAudioPlayer alloc] initWithData:data error:nil];
            if([self.player play]) return;
        }
    }
    AVSpeechUtterance *utterance=[AVSpeechUtterance speechUtteranceWithString:reply];
    utterance.voice=[AVSpeechSynthesisVoice voiceWithLanguage:@"en-GB"];
    [self.synth speakUtterance:utterance];
}
- (NSString *)mode { NSString *m=[self.prefs objectForKey:@"mode"];return [@[@"automatic",@"standalone",@"server"] containsObject:m]?m:@"automatic"; }
- (NSString *)modeTitle {return [[self mode] isEqual:@"standalone"]?@"Standalone":[[self mode] isEqual:@"server"]?@"Server only":@"Automatic";}
- (void)modeSettings {
    if(self.busy||self.recorder)return;
    id preference=[self.prefs objectForKey:@"experimentalLLM"];
    BOOL enabled=preference?[preference boolValue]:YES;
    NSUInteger context=[[self.prefs objectForKey:@"localContext"] unsignedIntegerValue]==256?256:128;
    NSString *message=[NSString stringWithFormat:@"Local speech pack: %@\nBundled mini Transformer: %@\nExperimental answers: %@\nBuilt-in model: 128-token context, trained on a small household Q&A dataset. Not general-purpose AI.",[SAWorker speechInstalled]?@"installed":@"not installed",[SAWorker bundledModelInstalled]?@"installed":@"not installed",enabled?@"enabled":@"disabled"];
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Processing mode" message:message preferredStyle:UIAlertControllerStyleAlert];
    for(NSString *mode in @[@"automatic",@"standalone",@"server"]){
        [a addAction:[UIAlertAction actionWithTitle:[mode capitalizedString] style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){
            [self.prefs setObject:mode forKey:@"mode"];[self.modeButton setTitle:[self modeTitle] forState:UIControlStateNormal];self.statusLabel.text=[self modeTitle];
            if([mode isEqual:@"standalone"])[self showDevices:@[]];
        }]];
    }
    [a addAction:[UIAlertAction actionWithTitle:enabled?@"Disable experimental AI":@"Enable experimental AI" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){[self.prefs setObject:@(!enabled) forKey:@"experimentalLLM"];}]];
    if(![SAWorker bundledModelInstalled])[a addAction:[UIAlertAction actionWithTitle:context==128?@"Use 256-token context":@"Use 128-token context" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){[self.prefs setObject:@(context==128?256:128) forKey:@"localContext"];}]];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)syncTimerNotification {
    UIApplication *app=[UIApplication sharedApplication];
    for(UILocalNotification *n in app.scheduledLocalNotifications){if([n.userInfo[@"smartTimer"] boolValue])[app cancelLocalNotification:n];}
    NSDate *deadline=[SAOffline timerDeadline:[NSUserDefaults standardUserDefaults]];
    if(deadline&&[deadline timeIntervalSinceNow]>0){
        UILocalNotification *n=[UILocalNotification new];n.fireDate=deadline;n.alertBody=@"Your Smart Assistant timer is finished.";n.soundName=UILocalNotificationDefaultSoundName;n.userInfo=@{@"smartTimer":@YES};[app scheduleLocalNotification:n];
    }
}
- (BOOL)answerCommand:(NSString *)text {
    NSUserDefaults *defaults=[NSUserDefaults standardUserDefaults];
    NSDate *before=[SAOffline timerDeadline:defaults];
    NSString *reply=[SAOffline replyForText:text defaults:defaults now:[NSDate date]];
    if(!reply)return NO;
    NSDate *after=[SAOffline timerDeadline:defaults];
    if(before!=after && ![before isEqual:after])[self syncTimerNotification];
    [self finish:@"Answered on iPad"];self.transcriptLabel.text=text;self.responseLabel.text=reply;[self playReply:reply audio:nil];return YES;
}
- (void)offlineBody:(NSDictionary *)body reason:(NSString *)reason {
    NSString *kind=body[@"kind"];
    [self showDevices:@[]];
    if([kind isEqual:@"control"]||[kind isEqual:@"dashboard"]){[self finish:@"Home Assistant unavailable — no action sent by offline fallback."];return;}
    [self.player stop];[self.synth stopSpeakingAtBoundary:AVSpeechBoundaryImmediate];
    self.busy=YES;self.statusLabel.text=[reason stringByAppendingString:@" — on-device processing"];
    NSUInteger g=++self.generation;
    SAWorker *worker=[SAWorker new];self.offlineWorker=worker;
    if([kind isEqual:@"voice"]){
        if(![SAWorker speechInstalled]){[self finish:@"Offline speech pack not installed. Type your request."];self.offlineWorker=nil;return;}
        NSData *wav=[[NSData alloc] initWithBase64EncodedString:body[@"audio"] options:0];
        dispatch_async(self.offlineQueue,^{@autoreleasepool{
            NSString *text=[worker transcribe:wav];
            dispatch_async(dispatch_get_main_queue(),^{
                if(g!=self.generation)return;
                if(!text.length){self.offlineWorker=nil;[self finish:@"Offline recognition failed. Try a supported command or type it."];return;}
                // The grammar can mishear commands. Show the result for explicit user confirmation.
                self.offlineWorker=nil;[self finish:@"Offline transcript — review and send"];self.transcriptLabel.text=text;self.field.text=text;
            });
        }});
    } else [self offlineText:body[@"text"] generation:g worker:worker];
}
- (void)offlineText:(NSString *)text generation:(NSUInteger)g worker:(SAWorker *)worker {
    if([self answerCommand:text]){self.offlineWorker=nil;return;}
    NSString *s=text.lowercaseString;
    if([s hasPrefix:@"turn "]||[s hasPrefix:@"status "]||[s containsString:@"home assistant"]){
        self.offlineWorker=nil;[self finish:@"Home Assistant needs a connection. No device action performed."];self.responseLabel.text=@"I cannot control devices offline.";[self playReply:self.responseLabel.text audio:nil];return;
    }
    id preference=[self.prefs objectForKey:@"experimentalLLM"];
    if((preference && ![preference boolValue])||![SAWorker modelInstalled]){
        self.offlineWorker=nil;[self finish:@"Standalone command mode"];self.responseLabel.text=@"I can handle local timers, notes, simple maths and the time. Enable the mini model in Processing mode for experimental answers, or use the server for general AI.";[self playReply:self.responseLabel.text audio:nil];return;
    }
    NSUInteger context=[[self.prefs objectForKey:@"localContext"] unsignedIntegerValue];
    self.statusLabel.text=@"Generating locally with the mini language model…";
    dispatch_async(self.offlineQueue,^{@autoreleasepool{
        NSString *reply=[worker generate:text context:context];
        dispatch_async(dispatch_get_main_queue(),^{
            if(g!=self.generation)return;
            self.offlineWorker=nil;
            [self finish:reply.length?@"Local mini model — limited training, unverified answer":@"Offline AI unavailable or timed out"];
            self.responseLabel.text=reply.length?reply:@"The local model could not answer. Try a shorter question or a built-in command.";
            [self playReply:self.responseLabel.text audio:nil];
        });
    }});
}
- (void)didReceiveMemoryWarning {
    [super didReceiveMemoryWarning];
    if(self.offlineWorker){[self.offlineWorker cancel];self.offlineWorker=nil;self.generation++;[self finish:@"Offline AI stopped due to low memory. Try a built-in command."];}
}
- (void)refresh { [self submit:@{@"kind":@"dashboard"}]; }
- (void)showDevices:(NSArray *)devices {
    for(UIView *v in [self.devices.arrangedSubviews copy]) {[self.devices removeArrangedSubview:v];[v removeFromSuperview];}
    if(!devices.count) [self.devices addArrangedSubview:[self label:@"No configured devices" size:19]];
    for(id obj in devices) {
        if(![obj isKindOfClass:[NSDictionary class]]) continue;
        NSString *name=obj[@"name"], *state=obj[@"state"], *unit=obj[@"unit"];
        if(![name isKindOfClass:[NSString class]] || ![state isKindOfClass:[NSString class]] || ![unit isKindOfClass:[NSString class]]) continue;
        UILabel *l=[self label:[NSString stringWithFormat:@"%@ — %@ %@",name,state,unit] size:19];
        if([obj[@"controllable"] boolValue] && ([state isEqual:@"on"] || [state isEqual:@"off"])) {
            NSString *action=[state isEqual:@"on"]?@"off":@"on";
            UIButton *b=[self button:[@"Turn " stringByAppendingString:action] action:@selector(deviceTapped:)];
            b.accessibilityIdentifier=[NSString stringWithFormat:@"%@|%@",action,name]; b.accessibilityLabel=[NSString stringWithFormat:@"Turn %@ %@",name,action];
            [self.devices addArrangedSubview:[self stack:@[l,b] vertical:NO]];
        } else [self.devices addArrangedSubview:l];
    }
}
- (void)deviceTapped:(UIButton *)sender {
    NSString *key=sender.accessibilityIdentifier; NSRange split=[key rangeOfString:@"|"]; if(split.location==NSNotFound) return;
    [self submit:@{@"kind":@"control",@"action":[key substringToIndex:split.location],@"name":[key substringFromIndex:split.location+1]}];
}
- (BOOL)textFieldShouldReturn:(UITextField *)field {[self sendText];return YES;}
- (void)sendText {
    if(self.busy || self.recorder) return;
    NSString *text=[self.field.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if(!text.length || text.length>1000) return;
    self.field.text=@""; [self.field resignFirstResponder]; self.transcriptLabel.text=text;
    [self submit:@{@"kind":@"text",@"text":text}];
}
- (void)micTapped {
    if(self.busy) return;
    if(self.recorder) { [self.recorder stop]; return; }
    BOOL hasGateway=[self requestFor:@"/jobs" body:nil]!=nil;
    if([[self mode] isEqual:@"server"]&&!hasGateway){self.statusLabel.text=@"Pair a local gateway before using server voice.";return;}
    if(([[self mode] isEqual:@"standalone"]||!hasGateway)&&![SAWorker speechInstalled]){self.statusLabel.text=@"Install the optional offline speech pack, or type your request.";return;}
    AVAudioSession *session=[AVAudioSession sharedInstance];
    [session requestRecordPermission:^(BOOL granted){dispatch_async(dispatch_get_main_queue(), ^{
        if(!granted) {self.statusLabel.text=@"Microphone permission denied.";return;}
        if(self.busy || self.recorder || [UIApplication sharedApplication].applicationState!=UIApplicationStateActive) return;
        [self.player stop]; [self.synth stopSpeakingAtBoundary:AVSpeechBoundaryImmediate];
        NSError *error=nil;
        if(![session setCategory:AVAudioSessionCategoryPlayAndRecord withOptions:AVAudioSessionCategoryOptionDefaultToSpeaker error:&error] || ![session setActive:YES error:&error]) { self.statusLabel.text=@"Microphone unavailable.";return; }
        self.recordingURL=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[[[NSUUID UUID] UUIDString] stringByAppendingPathExtension:@"wav"]]];
        NSDictionary *settings=@{AVFormatIDKey:@(kAudioFormatLinearPCM),AVSampleRateKey:@16000,AVNumberOfChannelsKey:@1,AVLinearPCMBitDepthKey:@16,AVLinearPCMIsBigEndianKey:@NO,AVLinearPCMIsFloatKey:@NO};
        self.recorder=[[AVAudioRecorder alloc] initWithURL:self.recordingURL settings:settings error:&error];
        self.recorder.delegate=self;
        if(![self.recorder recordForDuration:20]) { [self abortRecording]; self.statusLabel.text=@"Recording failed.";return; }
        [self.mic setTitle:@"Tap to stop" forState:UIControlStateNormal]; self.statusLabel.text=@"Listening — up to 20 seconds";
    });}];
}
- (void)audioRecorderDidFinishRecording:(AVAudioRecorder *)recorder successfully:(BOOL)flag {
    if(recorder!=self.recorder) return;
    NSData *data=flag ? [NSData dataWithContentsOfURL:self.recordingURL] : nil;
    [self abortRecording];
    [[AVAudioSession sharedInstance] setActive:NO error:nil];
    if(data.length<3200 || data.length>960000) {self.statusLabel.text=@"Recording too short or invalid. Try again.";return;}
    [self submit:@{@"kind":@"voice",@"audio":[data base64EncodedStringWithOptions:0]}];
}
@end

@interface AssistantDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic,strong) UIWindow *window;
@end
@implementation AssistantDelegate
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window=[[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.rootViewController=[AssistantController new]; [self.window makeKeyAndVisible]; return YES;
}
@end
int main(int argc,char **argv) { @autoreleasepool { return UIApplicationMain(argc,argv,nil,NSStringFromClass([AssistantDelegate class])); } }
