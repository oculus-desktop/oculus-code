// Builds sample projects in a temp dir and checks the detected tasks. No GUI.
int failures = 0;

string make_project (string name, HashTable<string, string> files) {
    var dir = Path.build_filename (Environment.get_variable ("TASKS_TEST_DIR"), name);
    foreach (var relative in files.get_keys ()) {
        var path = Path.build_filename (dir, relative);
        DirUtils.create_with_parents (Path.get_dirname (path), 0755);
        try {
            FileUtils.set_contents (path, files[relative]);
        } catch (Error e) {
            error ("%s", e.message);
        }
    }

    return dir;
}

void expect (string root, string command) {
    foreach (var task in Scratch.Plugins.Tasks.Providers.detect (root)) {
        if (task.command == command) {
            return;
        }
    }

    stderr.printf ("FAIL: %s: missing '%s'\n", Path.get_basename (root), command);
    failures++;
}

void expect_none (string root, string group) {
    foreach (var task in Scratch.Plugins.Tasks.Providers.detect (root)) {
        if (task.group == group) {
            stderr.printf ("FAIL: %s: unexpected %s task '%s'\n", Path.get_basename (root), group, task.label);
            failures++;
            return;
        }
    }
}

HashTable<string, string> files (string[] pairs) {
    var table = new HashTable<string, string> (str_hash, str_equal);
    for (int i = 0; i < pairs.length; i += 2) {
        table[pairs[i]] = pairs[i + 1];
    }

    return table;
}

void check_parsed (string name, Gee.List<Scratch.Plugins.Tasks.Task> tasks, string command) {
    foreach (var task in tasks) {
        if (task.command == command) {
            return;
        }
    }

    stderr.printf ("FAIL: parser %s: missing '%s'\n", name, command);
    failures++;
}

int main () {
    Environment.set_variable ("TASKS_TEST_DIR", Environment.get_tmp_dir () + "/tasks-test-" + Random.next_int ().to_string (), true);

    var dotnet = make_project ("dotnet", files ({
        "App.csproj", "<Project/>", "global.json", "{}",
        "Properties/launchSettings.json", "{\"profiles\":{\"https\":{},\"IIS Express\":{}}}"
    }));
    expect (dotnet, "dotnet test");
    expect (dotnet, "dotnet watch run");
    expect (dotnet, "dotnet run --launch-profile https");
    expect (dotnet, "dotnet run --launch-profile 'IIS Express'");

    var maven = make_project ("maven", files ({ "pom.xml", "<project><plugin>spring-boot-maven-plugin</plugin></project>", "mvnw", "" }));
    expect (maven, "./mvnw verify");
    expect (maven, "./mvnw spring-boot:run");

    var gradle = make_project ("gradle", files ({
        "build.gradle.kts", "plugins { application }\ntasks.register(\"lint\") { }\n", "gradlew", ""
    }));
    expect (gradle, "./gradlew build");
    expect (gradle, "./gradlew run");
    expect (gradle, "./gradlew lint");

    var python = make_project ("python", files ({
        "pyproject.toml", "[project]\nname = \"x\"\n[project.scripts]\nserve = \"x:main\"\n", "uv.lock", ""
    }));
    expect (python, "uv run pytest");
    expect (python, "uv run serve");
    var pip = make_project ("pip", files ({ "requirements.txt", "flask" }));
    expect (pip, ".venv/bin/python -m pytest");

    var rails = make_project ("rails", files ({ "Gemfile", "gem 'rails'", "bin/rails", "", "bin/dev", "", "spec/a_spec.rb", "" }));
    expect (rails, "bin/dev");
    expect (rails, "bundle exec rspec");
    expect (rails, "bin/rails db:migrate");

    var rust = make_project ("rust", files ({
        "Cargo.toml", "[package]\nname = \"x\"\n[[bin]]\nname = \"tool\"\npath = \"src/tool.rs\"\n",
        "src/bin/other.rs", "", "examples/demo.rs", ""
    }));
    expect (rust, "cargo clippy");
    expect (rust, "cargo run --bin tool");
    expect (rust, "cargo run --bin other");
    expect (rust, "cargo run --example demo");

    var golang = make_project ("golang", files ({ "go.mod", "module x", "cmd/server/main.go", "" }));
    expect (golang, "go test ./...");
    expect (golang, "go run ./cmd/server");

    var generic = make_project ("generic", files ({
        "mise.toml", "[tools]\nnode = \"22\"\n[tasks.lint]\nrun = \"x\"\n",
        "justfile", "default:\n    just --list\ndeploy env:\n    echo\n",
        "Makefile", "CC := gcc\nall: main\n.PHONY: all\nclean:\n\trm -f x\n",
        "package.json", "{\"scripts\":{\"dev\":\"vite\"}}", "pnpm-lock.yaml", "",
        ".devcontainer/devcontainer.json", "{ // comment\n \"image\": \"mcr.microsoft.com/devcontainers/base:ubuntu\" }"
    }));
    expect (generic, "mise run lint");
    expect (generic, "just deploy");
    expect (generic, "make clean");
    expect (generic, "pnpm run dev");
    expect (generic, "podman run --rm -it -v \"$PWD\":/workspace:Z -w /workspace mcr.microsoft.com/devcontainers/base:ubuntu bash");

    // Parsers for tool output
    check_parsed ("gradle", Scratch.Plugins.Tasks.Parsers.gradle (
        "Build tasks\n-----------\nassemble - Assembles the outputs.\nbuild - Assembles and tests.\n\nOther tasks\nlint - Lints.\n", "./gradlew"), "./gradlew lint");
    check_parsed ("cargo", Scratch.Plugins.Tasks.Parsers.cargo (
        "{\"packages\":[{\"targets\":[{\"name\":\"app\",\"kind\":[\"bin\"]},{\"name\":\"it\",\"kind\":[\"test\"]},{\"name\":\"lib\",\"kind\":[\"lib\"]}]}]}"), "cargo test --test it");
    check_parsed ("go", Scratch.Plugins.Tasks.Parsers.golang ("main /w/cmd/a\nutil /w/util\nmain /w\n", "/w"), "go run ./cmd/a");
    check_parsed ("go-root", Scratch.Plugins.Tasks.Parsers.golang ("main /w\n", "/w"), "go run .");
    check_parsed ("dotnet", Scratch.Plugins.Tasks.Parsers.dotnet_tests (
        "Build succeeded.\nThe following Tests are available:\n    Foo.Tests.Adds\n    Foo.Tests.Sub(1,2)\n"), "dotnet test --filter 'FullyQualifiedName~Foo.Tests.Sub'");
    check_parsed ("rake", Scratch.Plugins.Tasks.Parsers.rake ("rake db:migrate  # Migrate\nrake spec[arg]  # Run\n"), "bundle exec rake spec");

    var empty = make_project ("empty", files ({ "README.md", "hi" }));
    foreach (var group in new string[] { ".NET", "Maven", "Gradle", "Python", "Cargo", "Go", "mise", "just", "make" }) {
        expect_none (empty, group);
    }

    if (failures == 0) {
        print ("ok\n");
    }

    return failures;
}
