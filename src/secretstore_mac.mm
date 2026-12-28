// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// macOS: ARIS's secrets in the login keychain (service "ARIS", the name as
// the account)
#include "secretstore.h"

#import <Foundation/Foundation.h>
#import <Security/Security.h>

namespace SecretStore {

static NSMutableDictionary *query(const QString &name)
{
    NSMutableDictionary *q = [NSMutableDictionary dictionary];
    q[(__bridge id)kSecClass] = (__bridge id)kSecClassGenericPassword;
    q[(__bridge id)kSecAttrService] = @"ARIS";
    if (!name.isEmpty())
        q[(__bridge id)kSecAttrAccount] = name.toNSString();
    return q;
}

bool set(const QString &name, const QByteArray &secret)
{
    remove(name);
    NSMutableDictionary *q = query(name);
    q[(__bridge id)kSecValueData] = secret.toNSData();
    q[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
    return SecItemAdd((__bridge CFDictionaryRef)q, nullptr) == errSecSuccess;
}

QByteArray get(const QString &name)
{
    NSMutableDictionary *q = query(name);
    q[(__bridge id)kSecReturnData] = @YES;
    q[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
    CFTypeRef result = nullptr;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)q, &result) != errSecSuccess || !result)
        return {};
    const QByteArray out = QByteArray::fromNSData((__bridge NSData *)result);
    CFRelease(result);
    return out;
}

void remove(const QString &name)
{
    SecItemDelete((__bridge CFDictionaryRef)query(name));
}

QStringList list(const QString &prefix)
{
    QStringList out;
    NSMutableDictionary *q = query(QString());
    q[(__bridge id)kSecReturnAttributes] = @YES;
    q[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitAll;
    CFTypeRef result = nullptr;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)q, &result) != errSecSuccess || !result)
        return out;
    for (NSDictionary *item in (__bridge NSArray *)result) {
        const QString account = QString::fromNSString(item[(__bridge id)kSecAttrAccount]);
        if (account.startsWith(prefix))
            out << account;
    }
    CFRelease(result);
    return out;
}

} // namespace SecretStore
