    Q_PROPERTY(bool ultraBenchmarkEnabled READ ultraBenchmarkEnabled WRITE ultraSetBenchmarkEnabled
               NOTIFY ultraBenchmarkEnabledChanged)
    bool ultraBenchmarkEnabled() const;
    void ultraSetBenchmarkEnabled(bool enabled);
    Q_INVOKABLE bool ultraSaveRestorePoint(const QVariantMap &values);
    Q_INVOKABLE QVariantMap ultraRestorePoint() const;
    Q_INVOKABLE QVariantMap ultraLastBenchmark() const;
    Q_INVOKABLE QString ultraBenchmarkDirectory() const;
    Q_INVOKABLE void ultraRecordBenchmark(const QVariantList &samples, const QVariantMap &config);
