@isdefined(var"@withtempdata") || include("setup.jl")

@withtempdata begin
@testset "KITTI odometry" begin
    @test_throws DomainError loadkittiodometry(22; images=:none)
    @test_throws DomainError loadkittiodometry(0; images=:depth)
    d = loadkittiodometry(0; images=:none)
    @test length(d.times) == length(d.poses) == 4541
    @test isempty(d.left) && isempty(d.right)
    @test d.times[2] == 0.1037359
    @test d.Pleft == [718.856 0 607.1928 0; 0 718.856 185.2157 0; 0 0 1 0]
    @test d.Pright[1, 4] == -386.1448
    @test d.Tvelo[1, 2] == -0.9999672484946
    @test d.poses[1] ≈ [I zeros(3)] atol=1e-6
    @test d.poses[2][:,4] == [-0.04690294, -0.02839928, 0.8586941]
    @test all(p -> isapprox(p[:,1:3]' * p[:,1:3], I; atol=1e-5), d.poses)
    # Every sequence loads, with ground truth for the first 11 only
    for i in 0:21
        @test isnothing(loadkittiodometry(i; images=:none).poses) == (i > 10)
    end
    @test eltype(loadkittiodometry(4, Float32; images=:none).poses[1]) == Float32

    # The images are large downloads, so use empty files in their place
    for (images, cameras) in ((:gray, (0, 1)), (:color, (2, 3)))
        for c in cameras
            dir = joinpath(VisualGeometryDatasets.localpath(), "KITTIOdometry", string(images), "04", "image_$c")
            mkpath(dir)
            foreach(i -> touch(joinpath(dir, lpad(i, 6, '0') * ".png")), 0:270)
        end
        d = loadkittiodometry(4; images)
        @test length(d.left) == length(d.right) == length(d.times) == 271
        @test endswith(d.left[1], joinpath("image_$(cameras[1])", "000000.png"))
        @test endswith(d.right[end], joinpath("image_$(cameras[2])", "000270.png"))
        @test (d.Pleft[1, 4] == 0) == (images == :gray)
    end
end

# This test downloads 560 MB, so only run it when asked
if get(ENV, "VGD_TEST_KITTI", "") == "1"
@testset "KITTI odometry images" begin
    rm(joinpath(VisualGeometryDatasets.localpath(), "KITTIOdometry"); recursive=true)
    for images in (:gray, :color)
        d = loadkittiodometry(4; images)
        @test length(d.left) == length(d.right) == length(d.times) == 271
        @test all(f -> read(f, 4) == b"\x89PNG", [d.left; d.right])
        # Only the images are left behind
        @test readdir(joinpath(VisualGeometryDatasets.localpath(), "KITTIOdometry", string(images))) == ["04"]
    end
end
end
end
