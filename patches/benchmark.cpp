// CHIAKI ULTRA: local diagnostics run on the GUI thread.
static QSettings ultraStore()
{
    return QSettings(QCoreApplication::organizationName(), QStringLiteral("UltraDiagnostics"));
}

bool QmlSettings::ultraBenchmarkEnabled() const
{
    return ultraStore().value(QStringLiteral("record"), false).toBool();
}

void QmlSettings::ultraSetBenchmarkEnabled(bool enabled)
{
    auto store = ultraStore();
    if (store.value(QStringLiteral("record"), false).toBool() == enabled)
        return;
    store.setValue(QStringLiteral("record"), enabled);
    store.sync();
    if (store.status() != QSettings::NoError)
        qWarning() << "Ultra: could not save the benchmark preference";
    emit ultraBenchmarkEnabledChanged();
}

bool QmlSettings::ultraSaveRestorePoint(const QVariantMap &values)
{
    auto store = ultraStore();
    QVariantMap points = store.value(QStringLiteral("restorePoints")).toMap();
    points.insert(currentProfile(), values);
    store.setValue(QStringLiteral("restorePoints"), points);
    store.sync();
    return store.status() == QSettings::NoError;
}

QVariantMap QmlSettings::ultraRestorePoint() const
{
    auto store = ultraStore();
    const QString profile = currentProfile();
    const QVariantMap points = store.value(QStringLiteral("restorePoints")).toMap();
    if (points.contains(profile))
        return points.value(profile).toMap();

    // Keep restore points created by the original prototype readable.
    if (store.value(QStringLiteral("restoreProfile")).toString() == profile)
        return store.value(QStringLiteral("restore")).toMap();
    return {};
}

QVariantMap QmlSettings::ultraLastBenchmark() const
{
    return ultraStore().value(QStringLiteral("last")).toMap();
}

QString QmlSettings::ultraBenchmarkDirectory() const
{
    const QString data = QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation);
    return data.isEmpty() ? QString() : QDir(data).filePath(QStringLiteral("benchmarks"));
}

void QmlSettings::ultraRecordBenchmark(const QVariantList &samples, const QVariantMap &config)
{
    if (!ultraBenchmarkEnabled() || samples.size() != 60)
        return;

    double loss = 0.0, queue = 0.0, rate = 0.0;
    std::vector<double> ages;
    ages.reserve(samples.size());
    for (const auto &value : samples)
    {
        const auto m = value.toMap();
        const auto readMetric = [&m](const QString &key) {
            const auto field = m.value(key);
            bool ok = false;
            const double number = field.toDouble(&ok);
            return ok && field.typeId() != QMetaType::Bool && std::isfinite(number) ? number : -1.0;
        };
        const double age = readMetric(QStringLiteral("pendingMs"));
        const double l = readMetric(QStringLiteral("loss"));
        const double q = readMetric(QStringLiteral("queueDepth"));
        const double b = readMetric(QStringLiteral("bitrateMbps"));
        if (age < 0 || l < 0 || q < 0 || b < 0 ||
            readMetric(QStringLiteral("dropped")) < 0 || readMetric(QStringLiteral("lost")) < 0)
            return;
        ages.push_back(age);
        loss += l;
        queue += q;
        rate += b;
    }
    std::sort(ages.begin(), ages.end());
    const double n = static_cast<double>(ages.size());
    const double p95 = ages.at(static_cast<size_t>(std::ceil(0.95 * n) - 1));
    const double percent = 100.0 * loss / n;
    QString advice;
    if (percent > 0.5) advice = QStringLiteral("Pertes détectées : teste Ethernet ou réduis le débit de 20 % puis compare.");
    else if (p95 > 16.7 || queue / n > 1.5) advice = QStringLiteral("Attente vidéo élevée : teste Direct Mapping et le rendu rapide, puis compare les pertes d’images.");
    else advice = QStringLiteral("Indicateurs stables sur ce bloc. Compare le temps manette-écran et les saccades avant de modifier le profil.");
    QVariantMap summary{{QStringLiteral("samples"), static_cast<int>(samples.size())},
        {QStringLiteral("lossPercent"), percent}, {QStringLiteral("pendingP95Ms"), p95},
        {QStringLiteral("queueMean"), queue / n}, {QStringLiteral("bitrateMeanMbps"), rate / n},
        {QStringLiteral("advice"), advice}};
    const QString dir = ultraBenchmarkDirectory();
    if (dir.isEmpty() || !QDir().mkpath(dir))
    {
        qWarning() << "Ultra: benchmark directory unavailable";
        return;
    }
    const QString name = QDateTime::currentDateTimeUtc().toString(QStringLiteral("yyyyMMdd-HHmmss-zzz")) + QStringLiteral("-") + QUuid::createUuid().toString(QUuid::WithoutBraces) + QStringLiteral(".json");
    QSaveFile file(QDir(dir).filePath(name));
    QVariantMap effectiveConfig = config;
    effectiveConfig.insert(QStringLiteral("pendingOverflowDisabledByLauncher"), qgetenv("CHIAKI_ENABLE_PENDING_OVERFLOW") == QByteArray("0"));
    const QVariantMap report{{QStringLiteral("schema"), 1}, {QStringLiteral("config"), effectiveConfig},
        {QStringLiteral("summary"), summary}, {QStringLiteral("samples"), samples}};
    const QByteArray bytes = QJsonDocument::fromVariant(report).toJson(QJsonDocument::Indented);
    if (!file.open(QIODevice::WriteOnly) || file.write(bytes) != bytes.size() || !file.commit())
    {
        qWarning() << "Ultra: benchmark write failed";
        return;
    }
    auto store = ultraStore();
    store.setValue(QStringLiteral("last"), summary);
    store.sync();
}
