#include "snow_shot/translation/systemtranslation.h"

#include <QCoreApplication>
#include <QEventLoop>
#include <QObject>
#include <QTimer>

#include <cstdlib>
#include <iostream>

namespace {
void require(bool condition, const char* message) {
    if (!condition) {
        std::cerr << "Test failed: " << message << '\n';
        std::exit(1);
    }
}
} // namespace

int main(int argc, char** argv) {
    QCoreApplication app(argc, argv);

    require(snow_shot::translation::isSystemTranslationAvailable(),
            "macOS system translation should be available on macOS 15+");

    QObject receiver;
    QEventLoop loop;
    QString translated;
    QString error;

    QTimer::singleShot(15000, &loop, [&] {
        error = QStringLiteral("Timed out waiting for system translation");
        loop.quit();
    });

    const quint64 token = snow_shot::translation::startSystemTranslation(
        QStringLiteral("Hello, world!"), QStringLiteral("en"), QStringLiteral("zh-Hans"),
        &receiver, [&](const QString& text, const QString& err) {
            translated = text;
            error = err;
            loop.quit();
        });
    require(token != 0, "startSystemTranslation should return a non-zero token");
    loop.exec();

    if (!error.isEmpty()) {
        // On CI or machines without downloaded packs, a clean not-installed error is expected.
        require(error.contains(QStringLiteral("language pack"), Qt::CaseInsensitive) ||
                    !translated.isEmpty(),
                "Expected either translated text or a language-pack error");
    } else {
        require(!translated.trimmed().isEmpty(), "Translated text should not be empty");
    }

    // Verify cancellation of an immediate request does not crash or hang.
    const quint64 cancelToken = snow_shot::translation::startSystemTranslation(
        QStringLiteral("Cancel test"), QStringLiteral("en"), QStringLiteral("zh-Hans"), &receiver,
        [](const QString&, const QString&) {});
    require(cancelToken != 0, "Cancel test token should be non-zero");
    snow_shot::translation::cancelSystemTranslation(cancelToken);

    return 0;
}
