;;;; Python is the numeric engine: numpy and scipy, nothing else. Arrays come in
;;;; as memoryviews over Lisp-side buffers; results go back as numbers, lists,
;;;; or numpy arrays Lisp reads in place (py-buffer).

(in-package #:harness-demos-python-data-report)

(defparameter *python-setup* "
import numpy as np
import scipy
from scipy import stats, signal

def address(mv):
    return np.asarray(mv).ctypes.data

def batch_addresses(views):
    return [np.asarray(v).ctypes.data for v in views]

def batch_sum(views):
    return float(sum(np.asarray(v).sum() for v in views))

def concat_views(views):
    return np.concatenate([np.asarray(v) for v in views])

def as_array(mv):
    return np.asarray(mv)

# ---- taxi trips

def taxi_stats(distance, fare, tip):
    d = np.asarray(distance); f = np.asarray(fare); t = np.asarray(tip)
    desc = stats.describe(f)
    lr = stats.linregress(d, f)
    pr = stats.pearsonr(d, f)
    sr = stats.spearmanr(d, f)
    z = np.abs(stats.zscore(f))
    return dict(n=int(desc.nobs), mean=float(desc.mean), variance=float(desc.variance),
                skewness=float(desc.skewness), kurtosis=float(desc.kurtosis),
                min=float(desc.minmax[0]), max=float(desc.minmax[1]),
                slope=float(lr.slope), intercept=float(lr.intercept), r=float(lr.rvalue),
                stderr=float(lr.stderr), pearson=float(pr.statistic), spearman=float(sr.statistic),
                outliers=int((z > 4).sum()), outlier_cut=float(f.mean() + 4 * f.std()),
                tip_mean=float(t.mean()), distance_mean=float(d.mean()), distance_sum=float(d.sum()))

def distance_density(distance, top=20.0, bins=40, sample_step=50):
    d = np.asarray(distance)
    counts, edges = np.histogram(d, bins=bins, range=(0.0, top), density=True)
    kde = stats.gaussian_kde(d[::sample_step])
    mids = (edges[:-1] + edges[1:]) / 2
    grid = np.linspace(0.0, top, 81)
    share = float((d <= top).mean())
    return [mids.tolist(), counts.tolist(), grid.tolist(), (kde(grid) * share).tolist(),
            int(len(d[::sample_step]))]

def scatter_sample(distance, fare, step=1500):
    d = np.asarray(distance); f = np.asarray(fare)
    return [list(p) for p in zip(d[::step].tolist(), f[::step].tolist())]

def hourly_seasonality(counts):
    c = np.asarray(counts).astype(float)
    x = c - c.mean()
    power = np.abs(np.fft.rfft(x)) ** 2
    freqs = np.fft.rfftfreq(len(c), d=1.0)
    order = np.argsort(power[1:])[::-1][:3] + 1
    periods = [float(1.0 / freqs[i]) for i in order]
    trend = stats.linregress(np.arange(len(c)), c)
    day = np.convolve(c, np.ones(24) / 24, mode='valid')
    return [periods, float(trend.slope), float(trend.intercept), day.tolist(), c.astype(int).tolist()]

# ---- penguins

def penguin_tests(species, mass, flipper):
    s = np.asarray(species); m = np.asarray(mass).astype(float); fl = np.asarray(flipper).astype(float)
    groups = [m[s == k] for k in np.unique(s)]
    f = stats.f_oneway(*groups)
    k = stats.kruskal(*groups)
    pr = stats.pearsonr(fl, m)
    lr = stats.linregress(fl, m)
    return dict(f=float(f.statistic), f_p=float(f.pvalue), h=float(k.statistic), h_p=float(k.pvalue),
                r=float(pr.statistic), r_p=float(pr.pvalue), slope=float(lr.slope),
                intercept=float(lr.intercept),
                means=[float(g.mean()) for g in groups], counts=[int(len(g)) for g in groups],
                sds=[float(g.std(ddof=1)) for g in groups])

# ---- ECG

def load_ecg():
    global ecg, ecg_t
    from scipy import datasets
    ecg = datasets.electrocardiogram()
    ecg_t = np.arange(len(ecg), dtype=np.int64)
    return len(ecg)

def ecg_analysis(mv, fs=360.0):
    global ecg_filtered
    x = np.asarray(mv)
    b, a = signal.butter(3, [0.5, 40.0], btype='bandpass', fs=fs)
    ecg_filtered = np.ascontiguousarray(signal.filtfilt(b, a, x))
    peaks, _ = signal.find_peaks(ecg_filtered, height=0.5, distance=int(0.3 * fs))
    rr = np.diff(peaks) / fs
    hr = 60.0 / rr
    f, pxx = signal.welch(ecg_filtered, fs=fs, nperseg=4096)
    fr, pxr = signal.welch(x, fs=fs, nperseg=4096)
    keep = (f > 0) & (f <= 60)
    drift = float(fr[1:][np.argmax(pxr[1:])])
    return dict(peaks=int(len(peaks)), hr_mean=float(hr.mean()), hr_median=float(np.median(hr)), bpm=float(len(peaks) / (len(x) / fs / 60)), hr_min=float(hr.min()),
                hr_max=float(hr.max()), rr_sd_ms=float(rr.std(ddof=1) * 1000),
                peak_times=(peaks[1:] / fs).tolist(), hr=hr.tolist(),
                welch_f=f[keep].tolist(), welch_p=pxx[keep].tolist(),
                dominant=float(f[keep][np.argmax(pxx[keep])]), drift=drift,
                mean=float(x.mean()), sd=float(x.std(ddof=0)))

def ma_diff(mv, w=36):
    a = np.asarray(mv)
    b = np.convolve(ecg, np.ones(w) / w, mode='valid')
    return float(np.max(np.abs(a - b))) if len(a) == len(b) else float('inf')

def moving_average(mv, w=36):
    x = np.asarray(mv)
    return np.convolve(x, np.ones(w) / w, mode='valid')
")

(defun py-dict (object)
  "A Python dict result as a function of a key string."
  (lambda (key)
    (etypecase object
      (hash-table (multiple-value-bind (v found) (gethash key object)
                    (unless found (error "no key ~s in the Python result" key))
                    v)))))

(defun package-versions ()
  "(python numpy scipy) version strings."
  (list (py:python-version)
        (py:py-eval "np.__version__")
        (py:py-eval "scipy.__version__")))

(defun py-call-raw (callable &rest arguments)
  "PY-CALL keeping the result a python-object."
  (let ((py:*convert* nil))
    (apply #'py:py-call callable arguments)))
