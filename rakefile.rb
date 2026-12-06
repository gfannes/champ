require('fileutils')
require('shellwords')

DEFAULT_MODE = :small
RELEASE_OPTIONS = { safe: '--release=safe', fast: '--release=fast', small: '--release=small' }.freeze

here_dir = File.dirname(__FILE__)

task :default do
    sh 'rake -T'
end

desc 'Install'
task :install, %i[mode] do |_task, args|
    mode = args[:mode]&.to_sym || DEFAULT_MODE
    release = RELEASE_OPTIONS.values_at(mode).compact
    gubg_bin_dir = File.join(ENV.fetch('gubg'), 'bin')

    sh('zig', 'build', 'install', *release, '--prefix-exe-dir', gubg_bin_dir, '-freference-trace=10')
end

desc 'Run'
task :run, %i[extra mode] do |_task, args|
    mode = args[:mode]&.to_sym || DEFAULT_MODE
    release = RELEASE_OPTIONS.values_at(mode).compact
    extra = Shellwords.split(args[:extra].to_s)

    sh('zig', 'build', 'run', *release, '--', *extra)
end

desc 'Run all UTs'
task :ut, %i[filter] do |_task, args|
    filters = args[:filter].to_s.split(':').map { |filter| "-Dtest-filter=#{filter}" }
    sh('zig', 'build', 'test', *filters, '-freference-trace=10')
end

desc 'Clean'
task :clean do
    FileUtils.rm_rf('.zig-cache')
end

desc('Run ee tests')
task :ee do
    sh("rake install[debug]")

    ee_dir = File.join(here_dir, 'ee')

    tmp_dir = File.join(ee_dir, 'tmp')
    FileUtils.rm_rf(tmp_dir)
    FileUtils.mkdir(tmp_dir)

    fps = %w[
        date_in_filename.naft
        toy.naft
        defref.naft
        case.naft
        autodef.naft
        wbs.naft
        search.naft
        quote.naft
        date.naft
    ]
    fps = fps[-1..]

    fps.each do |fp|
        my_dir = File.join(tmp_dir, File.basename(fp, '.*'))

        sh("naft -u #{File.join(ee_dir, fp)} #{my_dir}")

        config_fp = File.join(my_dir, 'config.zon')
        config = <<~EOS
            .{
                .groves = .{
                    .{
                        .name = "test",
                        .filepath = "#{my_dir}",
                        .include = .{ "md" },
                    },
                },
                .selected_groves = .{ "test" },
            }
        EOS
        File.write(config_fp, config)

        # sh("champ -u #{config_fp} pl auro so1a auromatic")
        sh("champ -u #{config_fp} pl 2028")
        # sh("champ -u #{config_fp} ch amp")
        # sh("champ -u #{config_fp} ch mero")
    end
end
