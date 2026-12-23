@isdefined(var"@withtempdata") || include("setup.jl")

@withtempdata begin
@testset "TUM monoVO parsing" begin
    @test_throws DomainError loadtummonovo(0)
    @test_throws DomainError loadtummonovo(51)
    # Load a tiny made up sequence, placed where a downloaded one would be
    dir = joinpath(VisualGeometryDatasets.localpath(), "TUMMonoVO", "sequence_17")
    mkpath(joinpath(dir, "images"))
    foreach(i -> touch(joinpath(dir, "images", "0000$i.jpg")), 0:2)
    write(joinpath(dir, "camera.txt"), "0.5\t0.6\t0.5\t0.4\t0.9\n1280 1024\ncrop\n640 480\n")
    write(joinpath(dir, "pcalib.txt"), join(0:255, '\t'))
    write(joinpath(dir, "times.txt"), "00000 1461161056.25 1.5\n00001 1461161056.5 2.5\n00002 1461161056.75 3.5\n")
    s = sqrt(0.5)
    write(joinpath(dir, "groundtruthSync.txt"), "1461161056.25 1 2 3 0 0 $s $s\n1461161056.5 NaN NaN NaN NaN NaN NaN NaN\n1461161056.75 4 5 6 $s 0 0 $s\n")
    d = loadtummonovo(17)
    @test basename.(d.images) == ["00000.jpg", "00001.jpg", "00002.jpg"]
    @test d.times == [1461161056.25, 1461161056.5, 1461161056.75]
    @test d.exposures == [1.5, 2.5, 3.5]
    @test d.imsize == [1280, 1024]
    @test d.K ≈ [640 0 639.5; 0 614.4 409.1; 0 0 1]
    @test d.omega == 0.9
    @test d.invresponse == 0:255
    @test d.poses[1] ≈ [0 -1 0 1; 1 0 0 2; 0 0 1 3]
    @test isnothing(d.poses[2])
    @test d.poses[3] ≈ [1 0 0 4; 0 0 -1 5; 0 1 0 6]
    # Timestamps keep their precision
    d = loadtummonovo(17, Float32)
    @test eltype(d.K) == eltype(d.poses[1]) == eltype(d.exposures) == Float32
    @test d.times[2] == 1461161056.5
    # The rotations stored for sequences 1 to 16 are inverted
    mv(dir, joinpath(dirname(dir), "sequence_16"))
    @test loadtummonovo(16).poses[1] ≈ [0 1 0 1; -1 0 0 2; 0 0 1 3]
end

# This test downloads 244 MB, so only run it when asked
if get(ENV, "VGD_TEST_TUMMONOVO", "") == "1"
@testset "TUM monoVO sequence" begin
    d = loadtummonovo(14)
    @test length(d.images) == length(d.times) == length(d.exposures) == length(d.poses) == 1550
    @test isfile(d.images[1]) && isfile(d.images[end]) && isfile(d.vignette)
    @test issorted(d.times) && all(>(0), d.exposures)
    @test length(d.invresponse) == 256 && issorted(d.invresponse)
    @test count(!isnothing, d.poses) == 514
    @test all(p -> isnothing(p) || p[:,1:3]' * p[:,1:3] ≈ I, d.poses)
    p = d.poses[findfirst(!isnothing, d.poses)]
    @test p[:,4] == [-3.1216408370, 3.3188824012, -2.3650385111]
    @test p[1, 1] ≈ 2 * (0.6900740636^2 + 0.3797563449^2) - 1 atol=1e-6
    # The images and archives are not left duplicated
    @test !isfile(joinpath(dirname(d.vignette), "images.zip"))
end
end
end
