import numpy as np
import pandas as pd

def regular_hourly(data):
    """Insert missing hourly rows within each station's observed coverage."""
    station_frames = []
    for station, group in data.groupby('Location'):
        hours = pd.date_range(group.datetime.min(), group.datetime.max(), freq='h', name='datetime')
        aligned = group.set_index('datetime').drop(columns='Location').reindex(hours)
        aligned['Location'] = station
        station_frames.append(aligned.reset_index())
    hourly = pd.concat(station_frames, ignore_index=True)
    hourly = hourly.sort_values(['Location','datetime']).reset_index(drop=True)
    assert not hourly.duplicated(['Location','datetime']).any()
    return hourly

def build_features(hourly):
    """Construct model inputs using only data available at forecast issuance."""
    numeric = [c for c in hourly if c not in ['Location','datetime']]
    base = hourly.copy()
    # Rain and VWS have high missingness in the source dataset.
    inputs = [c for c in numeric if c not in ['Rain','VWS','PM2.5','WD']]

    # 1. Record missingness and carry past covariates forward for at most six hours.
    for column in inputs:
        base[column + '_missing'] = base[column].isna().astype('int8')
        base[column] = base.groupby('Location')[column].ffill(limit=6)

    # 2. Wind direction is circular: 359° and 1° should be close together.
    if 'WD' in base:
        base['WD_missing'] = base.WD.isna().astype('int8')
        for function in [np.sin, np.cos]:
            name = 'WD_' + function.__name__
            base[name] = function(np.deg2rad(base.WD))
            base[name] = base.groupby('Location')[name].ffill(limit=6)

    # 3. Current and historical PM2.5. Never impute the target or current persistence value.
    base['PM25_current'] = hourly['PM2.5']
    pm25 = base.groupby('Location')['PM25_current']
    for lag in [1, 3, 6, 12, 24, 48, 72, 96, 168]:
        base[f'PM25_lag_{lag}'] = pm25.shift(lag)
    for window in [3, 6, 12, 24, 48, 72, 168]:
        minimum = max(2, window//2)
        base[f'PM25_mean_{window}'] = pm25.transform(lambda x: x.rolling(window, min_periods=minimum).mean())
        base[f'PM25_std_{window}'] = pm25.transform(lambda x: x.rolling(window, min_periods=minimum).std())
    for lag in [1, 6, 24, 48]:
        base[f'PM25_change_{lag}'] = base.PM25_current - base[f'PM25_lag_{lag}']
    for window in [24, 72, 168]:
        base[f'PM25_count_{window}'] = pm25.transform(lambda x: x.rolling(window, min_periods=1).count())
        base[f'PM25_max_{window}'] = pm25.transform(lambda x: x.rolling(window, min_periods=window//2).max())

    # 4. Weather summaries and historical pollutant readings.
    for column in ['Temp','RH','WS','BP']:
        if column in inputs:
            for window in [6, 24, 72]:
                readings = base.groupby('Location')[column]
                base[f'{column}_mean_{window}'] = readings.transform(lambda x: x.rolling(window, min_periods=window//2).mean())
    for column in ['PM10','NO2','NOX','CO','SO2']:
        if column in inputs:
            for lag in [1, 6, 24]:
                base[f'{column}_lag_{lag}'] = base.groupby('Location')[column].shift(lag)

    # 5. Cyclical time features preserve the relationship between adjacent hours/months.
    cycles = [('hour',base.datetime.dt.hour,24), ('month',base.datetime.dt.month-1,12),
              ('weekday',base.datetime.dt.dayofweek,7)]
    for name, values, period in cycles:
        base[name + '_sin'] = np.sin(2*np.pi*values/period)
        base[name + '_cos'] = np.cos(2*np.pi*values/period)

    engineered = [c for c in base if c not in hourly.columns and c not in inputs]
    features = list(dict.fromkeys(['Location'] + inputs + engineered))
    assert 'PM2.5' not in features and 'datetime' not in features
    return base, features
