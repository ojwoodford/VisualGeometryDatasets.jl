# VisualGeometryDatasets

[![Build Status](https://github.com/ojwoodford/VisualGeometryDatasets.jl/actions/workflows/CI.yml/badge.svg?branch=main)](https://github.com/ojwoodford/VisualGeometryDatasets.jl/actions/workflows/CI.yml?query=branch%3Amain)

Helper functions for caching and loading Visual Geometry datasets. Code for each dataset is stored in a separate file. Currently included datasets are:
- [Bundle Adjustment in the Large](https://grail.cs.washington.edu/projects/bal/): `bal = loadbaldataset("problem-XX-XXXXX")`
- [CVPR 2020 RANSAC tutorial](https://github.com/ducha-aiki/ransac-tutorial-2020-data) (Barath, Mishkin et al.) tentative correspondences, with ground truth and images:
  - Homographies (EVD and HPatchesSeq): `pairs = loadransac2020homography("EVD", :val)`
  - Fundamental and essential matrices (PhotoTourism scenes): `pairs = loadransac2020twoview("st_peters_square", :val)`. Use `ransac2020scenes(:val)` to list the scenes. The `:train` split is a 92 GB download.
- [Least Squares Normalized Cross Correlation](https://arxiv.org/abs/1810.04320) image alignment data:
  - Images (`"graffiti2"`, with ground truth homographies and test regions, and `"rifle"`): `scenes = loadimagealignimages("graffiti2")`
  - Videos (`"book"`, `"bear"`, `"cat-plane"`), with initial target corners: `video = loadimagealignvideo("book")`
- [TUM monoVO](https://cvg.cit.tum.de/data/datasets/mono-dataset) photometrically calibrated monocular visual odometry sequences (1 to 50), with exposure times, camera response, vignette and start/end segment ground truth: `seq = loadtummonovo(14)`. Each sequence is a 0.2-2.5 GB download.
- [KITTI odometry](https://www.cvlibs.net/datasets/kitti/eval_odometry.php) stereo driving sequences (0 to 21), with calibration, and ground truth poses for sequences 0 to 10: `seq = loadkittiodometry(0)`. The grayscale images are a single 23 GB download for all sequences, and the color images (`images=:color`) 69 GB. Use `images=:none` to load just the calibration, timestamps and poses (2 MB).

Pull requests for supporting other datasets are welcomed.
