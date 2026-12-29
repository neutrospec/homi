// 연구 전용. SwiftPM·입력기와 별개인 process 에서 가짜 client 만 연결한다.
// macOS 27.3.1 의 비공개 IMK 동작을 비교한다. 실행 방법과 한계는 docs/research/apple-korean-ime-internals.md.
#import <Foundation/Foundation.h>
#import <InputMethodKit/InputMethodKit.h>

@interface NSObject (AdaptorProbe)
- (instancetype)initWithTextInputToAdapt:(id)input traits:(id)traits candidateMenu:(id)menu
    alwaysShowsComposingTextAsMarkedText:(BOOL)always;
- (instancetype)initWithTextDocumentToAdapt:(id)document;
- (void)setShowsComposingTextAsMarkedText:(BOOL)marked;
- (void)setDidInvalidateCacheBlock:(void (^)(void))block;
- (void)beginEdit;
- (void)endEdit;
@end

typedef NS_ENUM(int, Fault) { None, LateCaret, MissingCaret, IgnoreFirst, IgnoreSecond };

// 바깥으로 나오는 쓰기와 cache 무효화만 관찰한다. mark 뒤의 편집·확정이나 KIM 조합기는 흉내 내지 않는다.
@interface Field : NSObject
@property(copy) NSString *bundleIdentifier, *text;
@property BOOL documentAccess, pending;
@property Fault fault;
@property int replacements;
@property NSMutableString *calls;
@end

@implementation Field
- (BOOL)supportsProperty:(TSMDocumentPropertyTag)tag {
    return self.documentAccess && tag == kTSMDocumentSupportDocumentAccessPropertyTag;
}
- (NSRange)selectedRange {
    if (self.pending) {
        self.pending = NO;
        return NSMakeRange(self.fault == MissingCaret ? NSNotFound : 0, 0);
    }
    return NSMakeRange(self.text.length, 0);
}
- (NSRange)markedRange { return NSMakeRange(NSNotFound, 0); }
- (NSAttributedString *)attributedSubstringFromRange:(NSRange)range {
    if (range.location > self.text.length || range.length > self.text.length - range.location) return nil;
    return [[NSAttributedString alloc] initWithString:[self.text substringWithRange:range]];
}
- (void)insertText:(id)value replacementRange:(NSRange)range {
    NSString *s = [value isKindOfClass:NSString.class] ? value : [value string];
    if (range.location == NSNotFound) {
        [self.calls appendString:@"I"];
        self.text = [self.text stringByAppendingString:s];
        self.pending = self.fault == LateCaret || self.fault == MissingCaret;
    } else {
        [self.calls appendString:NSEqualRanges(range, NSMakeRange(0, 1)) ? @"R" : @"?"];
        self.replacements++;
        if ((self.fault == IgnoreFirst && self.replacements == 1) ||
            (self.fault == IgnoreSecond && self.replacements == 2)) return;
        self.text = [self.text stringByReplacingCharactersInRange:range withString:s];
    }
}
- (void)setMarkedText:(id)value selectionRange:(NSRange)selection replacementRange:(NSRange)range {
    if ([value length]) [self.calls appendString:@"M"]; // 초기 빈 mark 는 세지 않는다.
}
@end

static int run(NSString *app, Fault fault, BOOL access, NSString *expected) {
    Field *field = [Field new];
    field.bundleIdentifier = app;
    field.documentAccess = access;
    field.text = @"";
    field.calls = [NSMutableString string];
    field.fault = fault;
    id doc = [[NSClassFromString(@"IMKTextDocumentTextInputAdaptor") alloc]
        initWithTextInputToAdapt:field traits:nil candidateMenu:nil
        alwaysShowsComposingTextAsMarkedText:[app isEqual:@"com.apple.Terminal"]];
    [doc setShowsComposingTextAsMarkedText:NO];
    [doc setDidInvalidateCacheBlock:^{ [field.calls appendString:@"!"]; }];
    id<IMKTextInput> input = [[NSClassFromString(@"IMKTextInputTextDocumentAdaptor") alloc]
        initWithTextDocumentToAdapt:doc];
    if (!doc || !input) {
        fprintf(stderr, "BLOCKED: IMK adaptor unavailable\n");
        exit(2);
    }
    NSArray *steps = fault == IgnoreSecond ? @[@"ㅂ", @"배", @"백"] : @[@"ㅂ", @"배"];
    for (NSString *syllable in steps) {
        [doc beginEdit];
        [input setMarkedText:syllable selectionRange:NSMakeRange(1, 0)
            replacementRange:NSMakeRange(NSNotFound, NSNotFound)];
        [doc endEdit];
    }
    BOOL matches = [field.calls isEqual:expected];
    if (fault == IgnoreSecond) matches &= [field.text isEqual:@"배"];
    printf("%s %-22s access=%d fault=%d %s (expected %s)\n", matches ? "PASS" : "DIFF",
        app.UTF8String, access, fault, field.calls.UTF8String, expected.UTF8String);
    return !matches;
}

int main(void) {
    @autoreleasepool {
        @try {
            // 순서가 중요하다. 각 줄은 새 adaptor 를 만들고 process 안의 app 판정만 공유한다.
            int diffs = run(@"test.good", None, YES, @"IR");
            diffs += run(@"test.late", LateCaret, YES, @"I!M");
            diffs += run(@"test.late", None, YES, @"MM");
            diffs += run(@"test.other", None, YES, @"IR");
            diffs += run(@"test.missing", MissingCaret, YES, @"I!M");
            diffs += run(@"test.ignore", IgnoreFirst, YES, @"IR!");
            diffs += run(@"test.ignore", None, YES, @"MM");
            diffs += run(@"test.later", IgnoreSecond, YES, @"IRR");
            diffs += run(@"test.later", None, YES, @"IR");
            diffs += run(@"test.noaccess", None, NO, @"MM");
            diffs += run(@"com.google.Chrome", None, YES, @"MM");
            diffs += run(@"com.apple.Terminal", None, YES, @"MM");
            diffs += run(@"com.apple.Safari", LateCaret, YES, @"I!M");
            diffs += run(@"com.apple.Safari", None, YES, @"MM");
            diffs += run(@"com.apple.iCal", LateCaret, YES, @"I!M");
            diffs += run(@"com.apple.iCal", None, YES, @"IR");
            return diffs > 0;
        } @catch (NSException *exception) {
            fprintf(stderr, "BLOCKED: %s\n", exception.reason.UTF8String);
            return 2;
        }
    }
}
