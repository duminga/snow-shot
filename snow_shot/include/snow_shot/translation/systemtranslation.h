#ifndef SNOW_SHOT_TRANSLATION_SYSTEMTRANSLATION_H
#define SNOW_SHOT_TRANSLATION_SYSTEMTRANSLATION_H

#include <QObject>
#include <QString>

#include <functional>

namespace snow_shot::translation {
inline const QString systemTranslationId = QStringLiteral("system-translation");

using SystemTranslationCallback =
    std::function<void(const QString& translatedText, const QString& errorText)>;

[[nodiscard]] bool isSystemTranslationAvailable();

[[nodiscard]] quint64 startSystemTranslation(const QString& text, const QString& sourceLanguage,
                                               const QString& targetLanguage, QObject* receiver,
                                               SystemTranslationCallback callback);

void cancelSystemTranslation(quint64 token);
} // namespace snow_shot::translation

#endif
