#import "SAOffline.h"
#import <math.h>
#import <spawn.h>
#import <dlfcn.h>
#import <sys/wait.h>
#import <sys/stat.h>
#import <signal.h>
#import <unistd.h>
#import <fcntl.h>
#import <errno.h>
#import <TargetConditionals.h>
#if TARGET_OS_IPHONE
extern int sa_llm_generate(const char *,const char *,const char *,const char *,int,int (*)(void *),void *);
#endif

static NSString *const TimerKey=@"smart.offline.timer";
static NSString *const RemindersKey=@"smart.offline.reminders";
static NSString *const Root=@"/usr/libexec/smartassistant";
static NSArray *groups(NSString *pattern, NSString *text) {
    NSRegularExpression *re=[NSRegularExpression regularExpressionWithPattern:pattern options:0 error:NULL];
    NSTextCheckingResult *m=[re firstMatchInString:text options:0 range:NSMakeRange(0,text.length)];
    if(!m) return nil;
    NSMutableArray *a=[NSMutableArray array];
    for(NSUInteger i=1;i<m.numberOfRanges;i++) {
        NSRange range=[m rangeAtIndex:i]; [a addObject:range.location==NSNotFound?@"":[text substringWithRange:range]];
    }
    return a;
}
static double number(NSString *s) {
    NSDictionary *words=@{@"zero":@0,@"one":@1,@"two":@2,@"three":@3,@"four":@4,@"five":@5,@"six":@6,@"seven":@7,@"eight":@8,@"nine":@9,@"ten":@10,@"eleven":@11,@"twelve":@12,@"fifteen":@15,@"twenty":@20,@"thirty":@30,@"forty":@40,@"fifty":@50,@"sixty":@60};
    NSNumber *n=words[s]; return n?n.doubleValue:s.doubleValue;
}
@implementation SAOffline
+ (NSDate *)timerDeadline:(NSUserDefaults *)defaults {
    id v=[defaults objectForKey:TimerKey]; return [v isKindOfClass:[NSDate class]]?v:nil;
}
+ (BOOL)consumeExpiredTimer:(NSUserDefaults *)defaults now:(NSDate *)now {
    NSDate *deadline=[self timerDeadline:defaults];
    if(deadline && [deadline compare:now]!=NSOrderedDescending) { [defaults removeObjectForKey:TimerKey];return YES; }
    return NO;
}
+ (NSString *)replyForText:(NSString *)text defaults:(NSUserDefaults *)defaults now:(NSDate *)now {
    NSString *clean=[text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *s=[[clean lowercaseString] stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@".!? "]];
    if([@[@"hello",@"hi",@"hey",@"good morning",@"good evening"] containsObject:s]) return @"Hello! I am your local assistant.";
    if([@[@"thanks",@"thank you"] containsObject:s]) return @"You're welcome!";
    if([@[@"help",@"what can you do"] containsObject:s]) return @"I can tell the time and date, set or cancel a timer, calculate simple sums, and remember notes. Home controls need a connection.";
    if([@[@"what time is it",@"what is the time",@"time",@"what day is it",@"what is the date",@"date",@"today's date"] containsObject:s]) {
        NSDateFormatter *f=[NSDateFormatter new];
        f.dateStyle=[s containsString:@"date"]||[s containsString:@"day"]?NSDateFormatterFullStyle:NSDateFormatterNoStyle;
        f.timeStyle=f.dateStyle==NSDateFormatterNoStyle?NSDateFormatterShortStyle:NSDateFormatterNoStyle;
        return [f stringFromDate:now];
    }
    NSString *n=@"(-?[0-9]{1,8}(?:\\.[0-9]{1,6})?|zero|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|fifteen|twenty|thirty|forty|fifty|sixty)";
    NSArray *timer=groups([NSString stringWithFormat:@"^(?:set |start )?(?:a )?timer (?:for )?%@ (seconds?|minutes?|hours?)$",n],s);
    if(timer) {
        double duration=number(timer[0]); NSString *unit=timer[1];
        if([unit hasPrefix:@"minute"]) duration*=60; else if([unit hasPrefix:@"hour"]) duration*=3600;
        if(duration<1||duration>86400) return @"Choose a timer between one second and 24 hours.";
        [defaults setObject:[now dateByAddingTimeInterval:duration] forKey:TimerKey];
        return [NSString stringWithFormat:@"Timer set for %@ %@.",timer[0],unit];
    }
    if([@[@"cancel timer",@"cancel the timer",@"stop timer",@"stop the timer"] containsObject:s]) {
        [defaults removeObjectForKey:TimerKey];return @"Timer cancelled.";
    }
    if([@[@"timer status",@"how much time is left",@"how long is left"] containsObject:s]) {
        NSDate *deadline=[self timerDeadline:defaults]; double remaining=[deadline timeIntervalSinceDate:now];
        return deadline&&remaining>0?[NSString stringWithFormat:@"%.0f seconds remaining.",ceil(remaining)]:@"No active timer.";
    }
    NSArray *sum=groups([NSString stringWithFormat:@"^(?:what is |calculate )?%@\\s*(plus|minus|times|multiplied by|divided by|[+*/x-])\\s*%@$",n,n],s);
    if(sum) {
        double a=number(sum[0]),b=number(sum[2]),result=0;NSString *op=sum[1];
        if([@[@"+",@"plus"] containsObject:op]) result=a+b;
        else if([@[@"-",@"minus"] containsObject:op]) result=a-b;
        else if([@[@"*", @"x",@"times",@"multiplied by"] containsObject:op]) result=a*b;
        else {if(b==0)return @"Cannot divide by zero.";result=a/b;}
        return [NSString stringWithFormat:@"%.10g",result];
    }
    if([s hasPrefix:@"remember "] || [s hasPrefix:@"remind me to "]) {
        NSUInteger offset=[s hasPrefix:@"remember "]?9:13;
        NSString *note=[clean substringFromIndex:offset];
        if(!note.length||note.length>200)return @"Keep notes under 200 characters.";
        NSMutableArray *notes=[[defaults arrayForKey:RemindersKey] mutableCopy]?:[NSMutableArray array];
        if(notes.count>=20)return @"The local note list is full.";
        [notes addObject:note];[defaults setObject:notes forKey:RemindersKey];return @"Saved a local note (not a scheduled reminder).";
    }
    if([@[@"show notes",@"show reminders",@"what are my notes"] containsObject:s]) {
        NSArray *notes=[defaults arrayForKey:RemindersKey];return notes.count?[notes componentsJoinedByString:@"\n"]:@"No saved notes.";
    }
    if([s isEqual:@"clear notes"]){[defaults removeObjectForKey:RemindersKey];return @"Local notes cleared.";}
    return nil;
}
@end

@interface SAWorker ()
@property (atomic) BOOL cancelled;
@end
@implementation SAWorker
#if TARGET_OS_IPHONE
static int saWorkerCancelled(void *opaque) { return [(__bridge SAWorker *)opaque cancelled] ? 1 : 0; }
#endif
+ (BOOL)exists:(NSString *)name {return [[NSFileManager defaultManager] isExecutableFileAtPath:[Root stringByAppendingPathComponent:name]];}
+ (BOOL)speechInstalled {return [self exists:@"stt"]&&[[NSFileManager defaultManager] fileExistsAtPath:[Root stringByAppendingPathComponent:@"en-us/en-us"]];}
+ (BOOL)bundledModelInstalled {
    NSBundle *b=[NSBundle mainBundle];
    return [b pathForResource:@"assistant" ofType:@"bin"].length && [b pathForResource:@"tokenizer" ofType:@"bin"].length;
}
+ (BOOL)modelInstalled {return [self bundledModelInstalled] || ([self exists:@"llm"]&&[[NSFileManager defaultManager] fileExistsAtPath:[Root stringByAppendingPathComponent:@"assistant.bin"]]&&[[NSFileManager defaultManager] fileExistsAtPath:[Root stringByAppendingPathComponent:@"tokenizer.bin"]]);}
- (void)cancel {self.cancelled=YES;}
// Only fixed package-owned executables are allowed. No shell, no network, no inherited secrets.
- (NSString *)run:(NSString *)tool input:(NSData *)input args:(NSArray *)args limit:(NSTimeInterval)limit {
    if(self.cancelled||![[self class] exists:tool])return nil;
    NSString *dir=[NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]];
    NSFileManager *fm=[NSFileManager defaultManager];
    if(![fm createDirectoryAtPath:dir withIntermediateDirectories:NO attributes:@{NSFilePosixPermissions:@0700} error:NULL])return nil;
    NSString *inPath=[dir stringByAppendingPathComponent:@"input"],*outPath=[dir stringByAppendingPathComponent:@"output"];
    NSString *answer=nil;pid_t pid=0;
    if(![input writeToFile:inPath options:NSDataWritingAtomic error:NULL])goto cleanup;
    {
        // Resolve spawn dynamically: legacy iOS jailbreaks differ in process launch policy.
        typedef int (*SpawnFn)(pid_t *,const char *,const posix_spawn_file_actions_t *,const posix_spawnattr_t *,char *const [],char *const []);
        SpawnFn spawn=(SpawnFn)dlsym(RTLD_DEFAULT,"posix_spawn");
        if(!spawn)goto cleanup;
        NSString *exe=[Root stringByAppendingPathComponent:tool];
        NSMutableArray *all=[NSMutableArray arrayWithObjects:exe,inPath,outPath,nil];[all addObjectsFromArray:args];
        char *argv[12]={0}; if(all.count>=12)goto cleanup;
        for(NSUInteger i=0;i<all.count;i++)argv[i]=(char *)[all[i] fileSystemRepresentation];
        char *envp[]={"PATH=/usr/bin:/bin","LANG=C",NULL};
        if(spawn(&pid,exe.fileSystemRepresentation,NULL,NULL,argv,envp)!=0)goto cleanup;
        NSDate *deadline=[NSDate dateWithTimeIntervalSinceNow:limit];
        int status=0;BOOL completed=NO;
        for(;;){
            pid_t r=waitpid(pid,&status,WNOHANG);
            if(r==pid){completed=YES;break;}
            if(r<0){if(errno==EINTR)continue;break;}
            if(self.cancelled||[deadline timeIntervalSinceNow]<=0){kill(pid,SIGKILL);while(waitpid(pid,&status,0)<0&&errno==EINTR){}break;}
            usleep(100000);
        }
        if(completed&&!self.cancelled&&WIFEXITED(status)&&WEXITSTATUS(status)==0) {
            NSDictionary *attrs=[fm attributesOfItemAtPath:outPath error:NULL];
            if([attrs fileSize]<=8192){
                NSData *data=[NSData dataWithContentsOfFile:outPath];
                answer=[[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            }
        }
    }
cleanup:
    [fm removeItemAtPath:dir error:NULL];return answer.length?answer:nil;
}
- (NSString *)transcribe:(NSData *)wav {
    if(wav.length<3200||wav.length>960000||![[self class] speechInstalled])return nil;
    return [self run:@"stt" input:wav args:@[[Root stringByAppendingPathComponent:@"en-us"],[Root stringByAppendingPathComponent:@"commands.jsgf"]] limit:45];
}
- (NSString *)generate:(NSString *)prompt context:(NSUInteger)context {
    NSString *normalized=[[prompt lowercaseString] stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" .!?\n\t"]];
    NSData *input=[normalized dataUsingEncoding:NSUTF8StringEncoding];
#if TARGET_OS_IPHONE
    if([[self class] bundledModelInstalled]){
        // The bundled model is deliberately tiny, so in-process inference
        // avoids relying on jailbreak-specific child-process permissions.
        if(self.cancelled||!input.length||input.length>80)return nil;
        NSString *dir=[NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]];
        NSFileManager *fm=[NSFileManager defaultManager];
        if(![fm createDirectoryAtPath:dir withIntermediateDirectories:NO attributes:@{NSFilePosixPermissions:@0700} error:NULL])return nil;
        NSString *inPath=[dir stringByAppendingPathComponent:@"input"],*outPath=[dir stringByAppendingPathComponent:@"output"];
        NSString *model=[[NSBundle mainBundle] pathForResource:@"assistant" ofType:@"bin"];
        NSString *tokenizer=[[NSBundle mainBundle] pathForResource:@"tokenizer" ofType:@"bin"];
        NSString *answer=nil;
        if([input writeToFile:inPath options:NSDataWritingAtomic error:NULL]){
            int rc=sa_llm_generate(inPath.fileSystemRepresentation,outPath.fileSystemRepresentation,model.fileSystemRepresentation,tokenizer.fileSystemRepresentation,128,saWorkerCancelled,(__bridge void *)self);
            if(rc==0&&!self.cancelled)answer=[[[NSString alloc] initWithContentsOfFile:outPath encoding:NSUTF8StringEncoding error:NULL] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        }
        [fm removeItemAtPath:dir error:NULL];
        return answer.length?answer:nil;
    }
#endif
    if(!input.length||input.length>512||![[self class] modelInstalled])return nil;
    NSUInteger cap=context==256?256:128;
    return [self run:@"llm" input:input args:@[[Root stringByAppendingPathComponent:@"assistant.bin"],[Root stringByAppendingPathComponent:@"tokenizer.bin"],[NSString stringWithFormat:@"%lu",(unsigned long)cap]] limit:90];
}
@end
