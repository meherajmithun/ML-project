import numpy as np
import pandas as pd
import joblib
from pathlib import Path
import json
from feature_engineering import regular_hourly, build_features

def forecast_features(data_root, prepared_row, horizon):
    root = Path(data_root)
    if horizon not in (1,6,24):
        raise ValueError('Choose 1, 6 or 24 hours.')
    model = joblib.load(root / 'training' / f'selected_{horizon}h.joblib')
    row = pd.DataFrame([prepared_row]) if isinstance(prepared_row,dict) else prepared_row.copy()
    if len(row)!=1:
        raise ValueError('Supply one station-hour.')
    missing = (set(model.feature_names_in_) | {'Location','datetime','PM25_current','PM25_std_24','PM25_change_1'}) - set(row.columns)
    if missing:
        raise ValueError(f'Missing feature columns: {sorted(missing)}')
    schema = json.loads((root / 'feature_schema.json').read_text())
    if row['Location'].iloc[0] not in schema['stations']:
        raise ValueError('Unknown monitoring station.')
    if not np.isfinite(row['PM25_current'].iloc[0]) or row['PM25_current'].iloc[0]<0:
        raise ValueError('Observed nonnegative current PM2.5 is required.')
    prepared = model.named_steps['pre'].transform(row[list(model.feature_names_in_)])
    prediction = float(max(0,model.named_steps['model'].predict(prepared)[0]))
    bundle = joblib.load(root / 'evaluation' / f'adaptive_interval_{horizon}h.joblib')
    x = pd.DataFrame({'prediction':[prediction], 'current':row.PM25_current.to_numpy(),
        'variability':row.PM25_std_24.to_numpy(), 'change':row.PM25_change_1.abs().to_numpy(),
        'hour':pd.to_datetime(row.datetime).dt.hour.to_numpy()})
    sigma = (bundle['floor'] if bundle['scale_model'] is None else
             max(bundle['floor'],float(np.expm1(bundle['scale_model'].predict(x)[0]))))
    width = bundle['q']*sigma
    return {'horizon_hours':horizon,'pm25':prediction,'lower':max(0,prediction-width),
            'upper':prediction+width,'nominal_coverage':1-bundle['alpha'], 'method':'static_adaptive'}

def forecast_history(data_root, history, horizon):
    # Input must be quality-controlled raw measurements, including datetime and Location.
    root = Path(data_root)
    schema = json.loads((root / 'feature_schema.json').read_text())
    history = history.copy()
    history['datetime'] = pd.to_datetime(history['datetime'])
    if history.Location.nunique()!=1 or history.duplicated(['Location','datetime']).any():
        raise ValueError('Provide one station with unique hourly timestamps.')
    if not history.datetime.eq(history.datetime.dt.floor('h')).all():
        raise ValueError('Provide hourly timestamps.')
    for col in schema['raw_numeric_columns']:
        if col not in history:
            history[col] = np.nan
        history[col] = pd.to_numeric(history[col],errors='coerce').replace([np.inf,-np.inf],np.nan)
        if col in ['SO2','NO','NO2','NOX','CO','O3','PM2.5','PM10','WS','SR','Rain','VWS']:
            history.loc[history[col]<0,col] = np.nan
        if col=='RH': history.loc[~history[col].between(0,100),col]=np.nan
        if col=='WD': history.loc[~history[col].between(0,360),col]=np.nan
        history.loc[history[col].isin(schema['confirmed_sentinels'].get(col,[])),col]=np.nan
    hourly = regular_hourly(history[['Location','datetime']+schema['raw_numeric_columns']])
    base, _ = build_features(hourly)
    return forecast_features(root,base.iloc[[-1]],horizon)
