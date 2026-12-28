// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - macOS: is an app signed by Seyven?
#include "codesign_mac.h"

#import <Foundation/Foundation.h>
#import <Security/Security.h>

bool MacCodeSign::signedBySeyven(const QString &bundle)
{
    NSString *text = [NSString stringWithFormat:@"identifier \"org.seyven.aris\" and certificate root = H\"%s\"", kSeyvenCertificate];
    SecRequirementRef requirement = nullptr;
    if (SecRequirementCreateWithString((__bridge CFStringRef)text, kSecCSDefaultFlags, &requirement) != errSecSuccess)
        return false;
    bool ok = false;
    if (bundle.isEmpty()) {
        SecCodeRef self = nullptr;
        if (SecCodeCopySelf(kSecCSDefaultFlags, &self) == errSecSuccess) {
            ok = SecCodeCheckValidity(self, kSecCSDefaultFlags, requirement) == errSecSuccess;
            CFRelease(self);
        }
    } else {
        SecStaticCodeRef code = nullptr;
        NSURL *url = [NSURL fileURLWithPath:bundle.toNSString()];
        if (SecStaticCodeCreateWithPath((__bridge CFURLRef)url, kSecCSDefaultFlags, &code) == errSecSuccess) {
            // (every file of the bundle, its frameworks too)
            ok = SecStaticCodeCheckValidity(code, kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate,
                                            requirement) == errSecSuccess;
            CFRelease(code);
        }
    }
    CFRelease(requirement);
    return ok;
}
