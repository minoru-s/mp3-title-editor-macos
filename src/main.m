#import <Cocoa/Cocoa.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <sys/stat.h>

static NSString * const EditorDomain = @"local.codex.mp3titleeditor";

static NSError *EditorError(NSString *message) {
    return [NSError errorWithDomain:EditorDomain code:1 userInfo:@{NSLocalizedDescriptionKey: message}];
}

static NSString *FindTool(NSString *name) {
    NSArray<NSString *> *paths = @[
        [@"/usr/local/bin" stringByAppendingPathComponent:name],
        [@"/opt/homebrew/bin" stringByAppendingPathComponent:name],
        [@"/usr/bin" stringByAppendingPathComponent:name]
    ];
    for (NSString *path in paths) {
        if ([[NSFileManager defaultManager] isExecutableFileAtPath:path]) return path;
    }
    return nil;
}

static NSDictionary *RunTool(NSString *executable, NSArray<NSString *> *arguments, NSError **error) {
    NSTask *task = [[NSTask alloc] init];
    NSPipe *stdoutPipe = [NSPipe pipe];
    NSPipe *stderrPipe = [NSPipe pipe];
    task.executableURL = [NSURL fileURLWithPath:executable];
    task.arguments = arguments;
    task.standardOutput = stdoutPipe;
    task.standardError = stderrPipe;

    if (![task launchAndReturnError:error]) return nil;
    [task waitUntilExit];
    NSData *output = [[stdoutPipe fileHandleForReading] readDataToEndOfFile];
    NSData *errorData = [[stderrPipe fileHandleForReading] readDataToEndOfFile];
    NSString *errorText = [[NSString alloc] initWithData:errorData encoding:NSUTF8StringEncoding] ?: @"";
    errorText = [errorText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return @{ @"status": @(task.terminationStatus), @"output": output, @"error": errorText };
}

static NSString *ReadTitle(NSURL *url, NSError **error) {
    NSString *ffprobe = FindTool(@"ffprobe");
    if (!ffprobe) {
        if (error) *error = EditorError(@"必要なツール（ffprobe）が見つかりません。");
        return nil;
    }
    NSDictionary *result = RunTool(ffprobe, @[
        @"-v", @"error", @"-show_entries", @"format_tags=title", @"-of", @"json", url.path
    ], error);
    if (!result) return nil;
    if ([result[@"status"] intValue] != 0) {
        NSString *message = result[@"error"];
        if (error) *error = EditorError(message.length ? message : @"MP3を読み取れませんでした。");
        return nil;
    }
    NSDictionary *json = [NSJSONSerialization JSONObjectWithData:result[@"output"] options:0 error:error];
    if (!json) return nil;
    id title = json[@"format"][@"tags"][@"title"];
    return [title isKindOfClass:[NSString class]] ? title : @"";
}

@interface DropView : NSView
@property (nonatomic, copy) void (^fileHandler)(NSURL *url);
@property (nonatomic) BOOL active;
@end

@implementation DropView
- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    if (self) [self registerForDraggedTypes:@[NSPasteboardTypeFileURL]];
    return self;
}
- (void)setActive:(BOOL)active { _active = active; [self setNeedsDisplay:YES]; }
- (void)drawRect:(NSRect)dirtyRect {
    [super drawRect:dirtyRect];
    NSRect rect = NSInsetRect(self.bounds, 3, 3);
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:rect xRadius:18 yRadius:18];
    NSColor *fill = self.active
        ? [NSColor.controlAccentColor colorWithAlphaComponent:0.12]
        : [NSColor.controlBackgroundColor colorWithAlphaComponent:0.78];
    [fill setFill];
    [path fill];
    CGFloat dash[] = {7, 5};
    [path setLineDash:dash count:2 phase:0];
    path.lineWidth = self.active ? 3 : 2;
    [(self.active ? NSColor.controlAccentColor : [NSColor.separatorColor colorWithAlphaComponent:0.72]) setStroke];
    [path stroke];
}
- (NSURL *)draggedURL:(id<NSDraggingInfo>)sender {
    NSDictionary *options = @{NSPasteboardURLReadingFileURLsOnlyKey: @YES};
    NSArray *objects = [sender.draggingPasteboard readObjectsForClasses:@[[NSURL class]] options:options];
    return objects.firstObject;
}
- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender {
    NSURL *url = [self draggedURL:sender];
    if ([[url.pathExtension lowercaseString] isEqualToString:@"mp3"]) {
        self.active = YES;
        return NSDragOperationCopy;
    }
    return NSDragOperationNone;
}
- (void)draggingExited:(id<NSDraggingInfo>)sender { self.active = NO; }
- (BOOL)prepareForDragOperation:(id<NSDraggingInfo>)sender {
    return [[[[self draggedURL:sender] pathExtension] lowercaseString] isEqualToString:@"mp3"];
}
- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender {
    self.active = NO;
    NSURL *url = [self draggedURL:sender];
    if (![[url.pathExtension lowercaseString] isEqualToString:@"mp3"]) return NO;
    if (self.fileHandler) self.fileHandler(url);
    return YES;
}
@end

@interface AppDelegate : NSObject <NSApplicationDelegate, NSTextFieldDelegate>
@property NSWindow *window;
@property NSURL *selectedURL;
@property NSString *currentTitleRaw;
@property NSTextField *fileLabel;
@property NSTextField *filePathLabel;
@property NSTextField *currentTitle;
@property NSTextField *titleField;
@property NSButton *backupCheck;
@property NSButton *saveButton;
@property NSTextField *statusLabel;
@property NSImageView *statusIcon;
@property NSView *statusCard;
@end

@implementation AppDelegate
- (NSTextField *)label:(NSString *)text frame:(NSRect)frame size:(CGFloat)size weight:(NSFontWeight)weight color:(NSColor *)color {
    NSTextField *field = [NSTextField labelWithString:text];
    field.frame = frame;
    field.font = [NSFont systemFontOfSize:size weight:weight];
    field.textColor = color;
    field.lineBreakMode = NSLineBreakByWordWrapping;
    field.maximumNumberOfLines = 3;
    field.autoresizingMask = NSViewWidthSizable;
    return field;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    [self buildMenu];
    [self buildWindow];
    [NSApp activateIgnoringOtherApps:YES];
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender { return YES; }

- (void)buildMenu {
    NSMenu *main = [[NSMenu alloc] init];

    NSMenuItem *appItem = [[NSMenuItem alloc] init];
    [main addItem:appItem];
    NSMenu *appMenu = [[NSMenu alloc] init];
    [appMenu addItemWithTitle:@"MP3 タイトル編集について" action:@selector(orderFrontStandardAboutPanel:) keyEquivalent:@""];
    [appMenu addItem:[NSMenuItem separatorItem]];
    [appMenu addItemWithTitle:@"MP3 タイトル編集を隠す" action:@selector(hide:) keyEquivalent:@"h"];
    [appMenu addItem:[NSMenuItem separatorItem]];
    [appMenu addItemWithTitle:@"終了" action:@selector(terminate:) keyEquivalent:@"q"];
    appItem.submenu = appMenu;

    NSMenuItem *fileItem = [[NSMenuItem alloc] init];
    [main addItem:fileItem];
    NSMenu *fileMenu = [[NSMenu alloc] initWithTitle:@"ファイル"];
    NSMenuItem *openItem = [fileMenu addItemWithTitle:@"MP3を開く…" action:@selector(chooseFile:) keyEquivalent:@"o"];
    openItem.target = self;
    NSMenuItem *saveItem = [fileMenu addItemWithTitle:@"タイトルを変更" action:@selector(saveTitle:) keyEquivalent:@"s"];
    saveItem.target = self;
    fileItem.submenu = fileMenu;

    NSMenuItem *editItem = [[NSMenuItem alloc] init];
    [main addItem:editItem];
    NSMenu *editMenu = [[NSMenu alloc] initWithTitle:@"編集"];
    [editMenu addItemWithTitle:@"取り消す" action:@selector(undo:) keyEquivalent:@"z"];
    NSMenuItem *redo = [editMenu addItemWithTitle:@"やり直す" action:@selector(redo:) keyEquivalent:@"Z"];
    redo.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    [editMenu addItem:[NSMenuItem separatorItem]];
    [editMenu addItemWithTitle:@"カット" action:@selector(cut:) keyEquivalent:@"x"];
    [editMenu addItemWithTitle:@"コピー" action:@selector(copy:) keyEquivalent:@"c"];
    [editMenu addItemWithTitle:@"ペースト" action:@selector(paste:) keyEquivalent:@"v"];
    [editMenu addItemWithTitle:@"削除" action:@selector(delete:) keyEquivalent:@""];
    [editMenu addItem:[NSMenuItem separatorItem]];
    [editMenu addItemWithTitle:@"すべてを選択" action:@selector(selectAll:) keyEquivalent:@"a"];
    editItem.submenu = editMenu;

    NSApp.mainMenu = main;
}

- (void)buildWindow {
    self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 640, 650)
                                              styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskFullSizeContentView
                                                backing:NSBackingStoreBuffered defer:NO];
    self.window.title = @"MP3 タイトル編集";
    self.window.titleVisibility = NSWindowTitleHidden;
    self.window.titlebarAppearsTransparent = YES;
    self.window.movableByWindowBackground = YES;
    self.window.backgroundColor = NSColor.windowBackgroundColor;
    [self.window center];
    NSVisualEffectView *content = [[NSVisualEffectView alloc] initWithFrame:NSMakeRect(0, 0, 640, 650)];
    content.material = NSVisualEffectMaterialUnderWindowBackground;
    content.blendingMode = NSVisualEffectBlendingModeWithinWindow;
    content.state = NSVisualEffectStateActive;
    self.window.contentView = content;

    NSImageView *brandIcon = [[NSImageView alloc] initWithFrame:NSMakeRect(36, 558, 58, 58)];
    brandIcon.image = NSApp.applicationIconImage;
    brandIcon.imageScaling = NSImageScaleProportionallyUpOrDown;
    [content addSubview:brandIcon];
    [content addSubview:[self label:@"MP3 タイトル編集" frame:NSMakeRect(108, 583, 496, 30) size:24 weight:NSFontWeightBold color:NSColor.labelColor]];
    [content addSubview:[self label:@"曲名タグだけを、すばやく安全に書き換えます" frame:NSMakeRect(108, 558, 496, 22) size:13 weight:NSFontWeightRegular color:NSColor.secondaryLabelColor]];

    DropView *drop = [[DropView alloc] initWithFrame:NSMakeRect(36, 386, 568, 148)];
    drop.autoresizingMask = NSViewWidthSizable;
    NSImageView *dropSymbol = [[NSImageView alloc] initWithFrame:NSMakeRect(264, 91, 40, 40)];
    dropSymbol.image = [NSImage imageWithSystemSymbolName:@"waveform.badge.plus" accessibilityDescription:@"MP3を追加"];
    dropSymbol.contentTintColor = NSColor.controlAccentColor;
    dropSymbol.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:29 weight:NSFontWeightMedium];
    [drop addSubview:dropSymbol];
    self.fileLabel = [self label:@"MP3をここへドロップ" frame:NSMakeRect(24, 53, 520, 28) size:16 weight:NSFontWeightSemibold color:NSColor.labelColor];
    self.fileLabel.alignment = NSTextAlignmentCenter;
    [drop addSubview:self.fileLabel];
    NSTextField *dropHint = [self label:@"1ファイルずつ編集できます" frame:NSMakeRect(24, 27, 520, 20) size:12 weight:NSFontWeightRegular color:NSColor.secondaryLabelColor];
    dropHint.alignment = NSTextAlignmentCenter;
    [drop addSubview:dropHint];
    __weak typeof(self) weakSelf = self;
    drop.fileHandler = ^(NSURL *url) { [weakSelf loadURL:url]; };
    [content addSubview:drop];

    NSButton *choose = [NSButton buttonWithTitle:@"ファイルを選ぶ" target:self action:@selector(chooseFile:)];
    choose.frame = NSMakeRect(36, 345, 150, 30);
    choose.bezelStyle = NSBezelStyleRounded;
    choose.image = [NSImage imageWithSystemSymbolName:@"folder" accessibilityDescription:nil];
    choose.imagePosition = NSImageLeading;
    [content addSubview:choose];
    self.filePathLabel = [self label:@"⌘O でも選択できます" frame:NSMakeRect(200, 349, 404, 22) size:11 weight:NSFontWeightRegular color:NSColor.tertiaryLabelColor];
    self.filePathLabel.alignment = NSTextAlignmentRight;
    self.filePathLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [content addSubview:self.filePathLabel];

    [content addSubview:[self label:@"現在のタイトル" frame:NSMakeRect(36, 311, 568, 18) size:12 weight:NSFontWeightSemibold color:NSColor.secondaryLabelColor]];
    NSView *currentCard = [[NSView alloc] initWithFrame:NSMakeRect(36, 263, 568, 40)];
    currentCard.wantsLayer = YES;
    currentCard.layer.cornerRadius = 10;
    currentCard.layer.backgroundColor = [NSColor.controlBackgroundColor colorWithAlphaComponent:0.78].CGColor;
    currentCard.layer.borderWidth = 1;
    currentCard.layer.borderColor = [NSColor.separatorColor colorWithAlphaComponent:0.45].CGColor;
    self.currentTitle = [self label:@"ファイルを選ぶと表示されます" frame:NSMakeRect(14, 9, 540, 22) size:14 weight:NSFontWeightMedium color:NSColor.secondaryLabelColor];
    self.currentTitle.lineBreakMode = NSLineBreakByTruncatingTail;
    [currentCard addSubview:self.currentTitle];
    [content addSubview:currentCard];

    [content addSubview:[self label:@"新しいタイトル" frame:NSMakeRect(36, 230, 568, 18) size:12 weight:NSFontWeightSemibold color:NSColor.secondaryLabelColor]];
    self.titleField = [[NSTextField alloc] initWithFrame:NSMakeRect(36, 189, 568, 34)];
    self.titleField.placeholderString = @"ここに新しいタイトルを入力またはペースト";
    self.titleField.font = [NSFont systemFontOfSize:15 weight:NSFontWeightMedium];
    self.titleField.delegate = self;
    self.titleField.focusRingType = NSFocusRingTypeExterior;
    self.titleField.autoresizingMask = NSViewWidthSizable;
    self.titleField.toolTip = @"⌘Vでペーストできます";
    [content addSubview:self.titleField];
    [content addSubview:[self label:@"⌘Vでペースト  •  ⌘Aですべて選択  •  ⌘Sで保存" frame:NSMakeRect(36, 164, 568, 18) size:11 weight:NSFontWeightRegular color:NSColor.tertiaryLabelColor]];

    self.backupCheck = [NSButton checkboxWithTitle:@"変更前のコピーを同じフォルダに残す（推奨）" target:nil action:nil];
    self.backupCheck.frame = NSMakeRect(36, 128, 568, 24);
    self.backupCheck.state = NSControlStateValueOn;
    self.backupCheck.autoresizingMask = NSViewWidthSizable;
    [content addSubview:self.backupCheck];

    self.saveButton = [NSButton buttonWithTitle:@"タイトルを変更" target:self action:@selector(saveTitle:)];
    self.saveButton.frame = NSMakeRect(36, 76, 210, 40);
    self.saveButton.bezelStyle = NSBezelStyleRounded;
    self.saveButton.controlSize = NSControlSizeLarge;
    self.saveButton.image = [NSImage imageWithSystemSymbolName:@"tag.fill" accessibilityDescription:nil];
    self.saveButton.imagePosition = NSImageLeading;
    self.saveButton.keyEquivalent = @"\r";
    self.saveButton.enabled = NO;
    [content addSubview:self.saveButton];
    NSTextField *safetyNote = [self label:@"音声は再圧縮しません\nファイル名も変更しません" frame:NSMakeRect(267, 77, 337, 40) size:11 weight:NSFontWeightRegular color:NSColor.secondaryLabelColor];
    safetyNote.alignment = NSTextAlignmentRight;
    [content addSubview:safetyNote];

    self.statusCard = [[NSView alloc] initWithFrame:NSMakeRect(36, 22, 568, 42)];
    self.statusCard.wantsLayer = YES;
    self.statusCard.layer.cornerRadius = 11;
    self.statusIcon = [[NSImageView alloc] initWithFrame:NSMakeRect(13, 11, 20, 20)];
    [self.statusCard addSubview:self.statusIcon];
    self.statusLabel = [self label:@"" frame:NSMakeRect(42, 10, 512, 22) size:12 weight:NSFontWeightMedium color:NSColor.secondaryLabelColor];
    self.statusLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
    [self.statusCard addSubview:self.statusLabel];
    [content addSubview:self.statusCard];
    [self setStatus:@"MP3を選ぶと、現在のタイトルを自動で読み取ります" color:NSColor.secondaryLabelColor symbol:@"lock.shield"];
    [self.window makeKeyAndOrderFront:nil];
}

- (void)chooseFile:(id)sender {
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.title = @"MP3を選択";
    panel.allowedContentTypes = @[UTTypeMP3];
    panel.allowsMultipleSelection = NO;
    if ([panel runModal] == NSModalResponseOK) [self loadURL:panel.URL];
}

- (void)controlTextDidChange:(NSNotification *)notification {
    [self updateSaveButton];
}

- (void)updateSaveButton {
    NSString *title = [self.titleField.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    self.saveButton.enabled = self.selectedURL && title.length > 0 && ![title isEqualToString:(self.currentTitleRaw ?: @"")];
}

- (void)setStatus:(NSString *)text color:(NSColor *)color symbol:(NSString *)symbol {
    self.statusLabel.stringValue = text ?: @"";
    self.statusLabel.textColor = color;
    self.statusIcon.image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil];
    self.statusIcon.contentTintColor = color;
    self.statusIcon.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:14 weight:NSFontWeightSemibold];
    self.statusCard.layer.backgroundColor = [[color colorWithAlphaComponent:0.09] CGColor];
}

- (void)loadURL:(NSURL *)url {
    if (![[url.pathExtension lowercaseString] isEqualToString:@"mp3"]) {
        [self showError:EditorError(@"MP3ファイルを選んでください。")];
        return;
    }
    self.selectedURL = url;
    self.currentTitleRaw = nil;
    self.fileLabel.stringValue = url.lastPathComponent;
    self.filePathLabel.stringValue = url.path;
    self.currentTitle.stringValue = @"読み取り中…";
    self.currentTitle.textColor = NSColor.secondaryLabelColor;
    self.titleField.stringValue = @"";
    self.saveButton.enabled = NO;
    [self setStatus:@"タイトル情報を読み取っています…" color:NSColor.controlAccentColor symbol:@"waveform"];
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        NSString *title = ReadTitle(url, &error);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!title) {
                weakSelf.currentTitle.stringValue = @"読み取れませんでした";
                [weakSelf showError:error];
                return;
            }
            weakSelf.currentTitleRaw = title;
            weakSelf.currentTitle.stringValue = title.length ? title : @"（未設定）";
            weakSelf.currentTitle.textColor = title.length ? NSColor.labelColor : NSColor.secondaryLabelColor;
            weakSelf.titleField.stringValue = title;
            [weakSelf updateSaveButton];
            [weakSelf setStatus:@"新しいタイトルを入力してください" color:NSColor.secondaryLabelColor symbol:@"pencil.line"];
            [weakSelf.window makeFirstResponder:weakSelf.titleField];
        });
    });
}

- (NSURL *)backupURLFor:(NSURL *)source {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *directory = source.URLByDeletingLastPathComponent;
    NSString *base = source.URLByDeletingPathExtension.lastPathComponent;
    NSString *ext = source.pathExtension;
    NSURL *candidate = [directory URLByAppendingPathComponent:[NSString stringWithFormat:@"%@.タイトル変更前.%@", base, ext]];
    NSInteger number = 2;
    while ([fm fileExistsAtPath:candidate.path]) {
        candidate = [directory URLByAppendingPathComponent:[NSString stringWithFormat:@"%@.タイトル変更前 %ld.%@", base, (long)number, ext]];
        number++;
    }
    return candidate;
}

- (NSURL *)writeTitle:(NSString *)title toURL:(NSURL *)source backup:(BOOL)makeBackup error:(NSError **)error {
    NSString *ffmpeg = FindTool(@"ffmpeg");
    if (!ffmpeg) {
        if (error) *error = EditorError(@"必要なツール（ffmpeg）が見つかりません。");
        return nil;
    }
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *directory = source.URLByDeletingLastPathComponent;
    NSString *base = source.URLByDeletingPathExtension.lastPathComponent;
    NSURL *temporary = [directory URLByAppendingPathComponent:[NSString stringWithFormat:@".%@.retag-%@.mp3", base, NSUUID.UUID.UUIDString]];
    NSDictionary *attributes = [fm attributesOfItemAtPath:source.path error:nil];
    NSDictionary *result = RunTool(ffmpeg, @[
        @"-nostdin", @"-hide_banner", @"-loglevel", @"error", @"-y",
        @"-i", source.path,
        @"-map", @"0", @"-c", @"copy", @"-map_metadata", @"0",
        @"-metadata", [@"title=" stringByAppendingString:title], @"-id3v2_version", @"3",
        temporary.path
    ], error);
    if (!result) return nil;
    if ([result[@"status"] intValue] != 0) {
        [fm removeItemAtURL:temporary error:nil];
        NSString *message = result[@"error"];
        if (error) *error = EditorError(message.length ? message : @"MP3の処理に失敗しました。");
        return nil;
    }

    NSString *verified = ReadTitle(temporary, error);
    if (![verified isEqualToString:title]) {
        [fm removeItemAtURL:temporary error:nil];
        if (error && !*error) *error = EditorError(@"書き込んだタイトルを確認できなかったため、元ファイルは変更していません。");
        return nil;
    }

    NSURL *backupURL = nil;
    if (makeBackup) {
        backupURL = [self backupURLFor:source];
        if (![fm copyItemAtURL:source toURL:backupURL error:error]) {
            [fm removeItemAtURL:temporary error:nil];
            return nil;
        }
    }

    if (rename(temporary.fileSystemRepresentation, source.fileSystemRepresentation) != 0) {
        NSString *message = [NSString stringWithUTF8String:strerror(errno)];
        [fm removeItemAtURL:temporary error:nil];
        if (backupURL) [fm removeItemAtURL:backupURL error:nil];
        if (error) *error = EditorError([@"元ファイルの置き換えに失敗しました。 " stringByAppendingString:message]);
        return nil;
    }
    NSMutableDictionary *preserved = [NSMutableDictionary dictionary];
    if (attributes[NSFilePosixPermissions]) preserved[NSFilePosixPermissions] = attributes[NSFilePosixPermissions];
    if (attributes[NSFileCreationDate]) preserved[NSFileCreationDate] = attributes[NSFileCreationDate];
    if (preserved.count) [fm setAttributes:preserved ofItemAtPath:source.path error:nil];
    return backupURL ?: (NSURL *)NSNull.null;
}

- (void)saveTitle:(id)sender {
    if (!self.selectedURL) { [self showError:EditorError(@"先にMP3ファイルを選んでください。")]; return; }
    NSString *title = [self.titleField.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!title.length) { [self showError:EditorError(@"新しいタイトルを入力してください。")]; return; }
    if ([title isEqualToString:(self.currentTitleRaw ?: @"")]) {
        [self setStatus:@"現在と同じタイトルです。変更内容を入力してください" color:NSColor.secondaryLabelColor symbol:@"equal.circle"];
        return;
    }
    NSURL *source = self.selectedURL;
    BOOL backup = self.backupCheck.state == NSControlStateValueOn;
    self.saveButton.enabled = NO;
    [self setStatus:@"タイトルを書き換えて、結果を確認しています…" color:NSColor.controlAccentColor symbol:@"arrow.triangle.2.circlepath"];
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        NSURL *backupURL = [weakSelf writeTitle:title toURL:source backup:backup error:&error];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!backupURL) { [weakSelf showError:error]; return; }
            weakSelf.currentTitleRaw = title;
            weakSelf.currentTitle.stringValue = title;
            weakSelf.currentTitle.textColor = NSColor.labelColor;
            [weakSelf updateSaveButton];
            NSString *message = backupURL == (id)NSNull.null
                ? @"変更しました。"
                : [NSString stringWithFormat:@"変更しました。変更前コピー: %@", backupURL.lastPathComponent];
            [weakSelf setStatus:message color:NSColor.systemGreenColor symbol:@"checkmark.circle.fill"];
        });
    });
}

- (void)showError:(NSError *)error {
    [self setStatus:(error.localizedDescription ?: @"エラーが発生しました。") color:NSColor.systemRedColor symbol:@"exclamationmark.triangle.fill"];
    [self updateSaveButton];
    NSBeep();
}
@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSApplication *application = NSApplication.sharedApplication;
        AppDelegate *delegate = [[AppDelegate alloc] init];
        application.delegate = delegate;
        [application setActivationPolicy:NSApplicationActivationPolicyRegular];
        [application run];
    }
    return 0;
}
