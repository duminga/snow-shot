#include "snow_shot/translation/systemtranslation.h"

#include <QCoreApplication>
#include <QHash>
#include <QMetaObject>
#include <QMutex>
#include <QMutexLocker>
#include <QPointer>

#include <cstdint>
#include <utility>

extern "C" {
bool snow_macos_system_translation_available(void);
using SnowSystemTranslationCompletion = void (*)(uint64_t token, const char* translatedText,
                                                 const char* errorText);
uint64_t snow_macos_system_translate(const char* text, const char* sourceLanguage,
                                     const char* targetLanguage,
                                     SnowSystemTranslationCompletion completion);
void snow_macos_system_translation_cancel(uint64_t token);
}

namespace snow_shot::translation {
namespace {
struct PendingSystemTranslation {
    QPointer<QObject> receiver;
    SystemTranslationCallback callback;
};

QMutex& registryMutex() {
    static QMutex mutex;
    return mutex;
}

QHash<quint64, PendingSystemTranslation>& pendingRequests() {
    static QHash<quint64, PendingSystemTranslation> requests;
    return requests;
}

QString formatSystemTranslationError(const QString& rawError) {
    if (rawError.startsWith(QStringLiteral("LANGUAGE_PACK_NOT_INSTALLED:"))) {
        return QCoreApplication::translate(
            "SystemTranslation",
            "Offline translation language pack is not installed. Download the required languages in "
            "System Settings > General > Language & Region > Translation Languages.");
    }
    if (rawError.startsWith(QStringLiteral("UNSUPPORTED_LANGUAGE_PAIR:"))) {
        return QCoreApplication::translate(
            "SystemTranslation",
            "macOS system translation does not support this language pair.");
    }
    if (rawError == QStringLiteral("UNAVAILABLE")) {
        return QCoreApplication::translate(
            "SystemTranslation", "System translation requires macOS 15.0 or later.");
    }
    if (rawError.startsWith(QStringLiteral("TRANSLATION_FAILED:"))) {
        const QString detail = rawError.mid(QStringLiteral("TRANSLATION_FAILED:").size());
        return QCoreApplication::translate("SystemTranslation", "System translation failed: %1")
            .arg(detail);
    }
    return rawError.isEmpty()
               ? QCoreApplication::translate("SystemTranslation", "System translation failed.")
               : rawError;
}

void onSystemTranslationCompleted(uint64_t token, const char* translatedText,
                                  const char* errorText) {
    PendingSystemTranslation pending;
    {
        QMutexLocker lock(&registryMutex());
        const auto it = pendingRequests().find(token);
        if (it == pendingRequests().end()) {
            return;
        }
        pending = std::move(it.value());
        pendingRequests().erase(it);
    }

    if (pending.receiver.isNull() || !pending.callback) {
        return;
    }

    const QString translated =
        translatedText != nullptr ? QString::fromUtf8(translatedText) : QString();
    const QString error =
        errorText != nullptr ? formatSystemTranslationError(QString::fromUtf8(errorText))
                             : QString();

    QObject* receiver = pending.receiver.data();
    auto callback = std::move(pending.callback);
    QMetaObject::invokeMethod(
        receiver,
        [receiverPtr = QPointer<QObject>(receiver), cb = std::move(callback), translated, error]() {
            if (!receiverPtr.isNull() && cb) {
                cb(translated, error);
            }
        },
        Qt::QueuedConnection);
}
} // namespace

bool isSystemTranslationAvailable() {
    return snow_macos_system_translation_available();
}

quint64 startSystemTranslation(const QString& text, const QString& sourceLanguage,
                               const QString& targetLanguage, QObject* receiver,
                               SystemTranslationCallback callback) {
    if (receiver == nullptr || !callback || !isSystemTranslationAvailable()) {
        return 0;
    }

    const QByteArray utf8Text = text.toUtf8();
    const QByteArray utf8Source = sourceLanguage.toUtf8();
    const QByteArray utf8Target = targetLanguage.toUtf8();

    QMutexLocker lock(&registryMutex());
    const quint64 token = snow_macos_system_translate(
        utf8Text.constData(), utf8Source.constData(), utf8Target.constData(),
        &onSystemTranslationCompleted);
    if (token == 0) {
        return 0;
    }
    pendingRequests().insert(token, {QPointer<QObject>(receiver), std::move(callback)});
    return token;
}

void cancelSystemTranslation(quint64 token) {
    if (token == 0) {
        return;
    }
    {
        QMutexLocker lock(&registryMutex());
        pendingRequests().remove(token);
    }
    snow_macos_system_translation_cancel(token);
}
} // namespace snow_shot::translation
