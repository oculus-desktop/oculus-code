// Builds sample projects in a temp dir and checks the detected tasks. No GUI.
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

bool detects (string root, string command) {
    foreach (var task in Scratch.Plugins.Tasks.Providers.detect (root)) {
        if (task.command == command) {
            return true;
        }
    }

    return false;
}

void expect (string root, string command) {
    Test.message ("%s: %s", Path.get_basename (root), command);
    assert_true (detects (root, command));
}

void expect_none (string root, string group) {
    foreach (var task in Scratch.Plugins.Tasks.Providers.detect (root)) {
        assert_cmpstr (task.group, NE, group);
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
    var found = false;
    foreach (var task in tasks) {
        found = found || task.command == command;
    }

    Test.message ("parser %s: %s", name, command);
    assert_true (found);
}

// A folder of the case's own for its projects, removed again afterwards
string projects;

void set_up (void* fixture) {
    try {
        projects = DirUtils.make_tmp ("tasks-test-XXXXXX");
    } catch (Error e) {
        error ("%s", e.message);
    }

    Environment.set_variable ("TASKS_TEST_DIR", projects, true);
}

void tear_down (void* fixture) {
    try {
        new Subprocess (SubprocessFlags.NONE, "rm", "-rf", projects).wait_check ();
    } catch (Error e) {
        error ("%s", e.message);
    }
}

void dotnet_case () {
    var dotnet = make_project ("dotnet", files ({
        "App.csproj", "<Project/>", "global.json", "{}",
        "Properties/launchSettings.json", "{\"profiles\":{\"https\":{},\"IIS Express\":{}}}"
    }));
    expect (dotnet, "dotnet test");
    expect (dotnet, "dotnet watch run");
    expect (dotnet, "dotnet run --launch-profile https");
    expect (dotnet, "dotnet run --launch-profile 'IIS Express'");
}

void maven_case () {
    var maven = make_project ("maven", files ({ "pom.xml", "<project><plugin>spring-boot-maven-plugin</plugin></project>", "mvnw", "" }));
    expect (maven, "./mvnw verify");
    expect (maven, "./mvnw spring-boot:run");
}

void gradle_case () {
    var gradle = make_project ("gradle", files ({
        "build.gradle.kts", "plugins { application }\ntasks.register(\"lint\") { }\n", "gradlew", ""
    }));
    expect (gradle, "./gradlew build");
    expect (gradle, "./gradlew run");
    expect (gradle, "./gradlew lint");
}

void python_case () {
    var python = make_project ("python", files ({
        "pyproject.toml", "[project]\nname = \"x\"\n[project.scripts]\nserve = \"x:main\"\n", "uv.lock", ""
    }));
    expect (python, "uv run pytest");
    expect (python, "uv run serve");
    var pip = make_project ("pip", files ({ "requirements.txt", "flask" }));
    expect (pip, ".venv/bin/python -m pytest");
}

void rails_case () {
    var rails = make_project ("rails", files ({ "Gemfile", "gem 'rails'", "bin/rails", "", "bin/dev", "", "spec/a_spec.rb", "" }));
    expect (rails, "bin/dev");
    expect (rails, "bundle exec rspec");
    expect (rails, "bin/rails db:migrate");
}

void rust_case () {
    var rust = make_project ("rust", files ({
        "Cargo.toml", "[package]\nname = \"x\"\n[[bin]]\nname = \"tool\"\npath = \"src/tool.rs\"\n",
        "src/bin/other.rs", "", "examples/demo.rs", ""
    }));
    expect (rust, "cargo clippy");
    expect (rust, "cargo run --bin tool");
    expect (rust, "cargo run --bin other");
    expect (rust, "cargo run --example demo");
}

void golang_case () {
    var golang = make_project ("golang", files ({ "go.mod", "module x", "cmd/server/main.go", "" }));
    expect (golang, "go test ./...");
    expect (golang, "go run ./cmd/server");
}

void generic_case () {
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
}

void parsers_case () {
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
}

void empty_case () {
    var empty = make_project ("empty", files ({ "README.md", "hi" }));
    foreach (var group in new string[] { ".NET", "Maven", "Gradle", "Python", "Cargo", "Go", "mise", "just", "make" }) {
        expect_none (empty, group);
    }
}

int main (string[] args) {
    Test.init (ref args);
    var suite = new TestSuite ("tasks");
    suite.add (new TestCase ("dotnet", set_up, (fixture) => dotnet_case (), tear_down));
    suite.add (new TestCase ("maven", set_up, (fixture) => maven_case (), tear_down));
    suite.add (new TestCase ("gradle", set_up, (fixture) => gradle_case (), tear_down));
    suite.add (new TestCase ("python", set_up, (fixture) => python_case (), tear_down));
    suite.add (new TestCase ("rails", set_up, (fixture) => rails_case (), tear_down));
    suite.add (new TestCase ("rust", set_up, (fixture) => rust_case (), tear_down));
    suite.add (new TestCase ("golang", set_up, (fixture) => golang_case (), tear_down));
    suite.add (new TestCase ("generic", set_up, (fixture) => generic_case (), tear_down));
    suite.add (new TestCase ("empty", set_up, (fixture) => empty_case (), tear_down));
    TestSuite.get_root ().add_suite ((owned) suite);
    // Nothing to set up
    Test.add_func ("/tasks/parsers", parsers_case);
    return Test.run ();
}
