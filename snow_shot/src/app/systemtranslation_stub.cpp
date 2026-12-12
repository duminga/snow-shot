#include "snow_shot/translation/systemtranslation.h"

namespace snow_shot::translation {
bool isSystemTranslationAvailable() {
    return false;
}

quint64 startSystemTranslation(const QString&, const QString&, const QString&, QObject*,
                               SystemTranslationCallback) {
    return 0;
}

void cancelSystemTranslation(quint64) {}
} // namespace snow_shot::translation
