defmodule Exdock.DockerTest.GitServer do
  @moduledoc """
  A private Git host inside the nested daemon.

  It serves real repositories over HTTP and only accepts a token, so the released
  server reads them like those of any other host. The container also has SOPS and the
  key pair that encrypts files for the server.
  """

  alias Exdock.DockerTest.Harness, as: H

  @container "suite-git"
  @token "read-token"

  @doc "Starts the host and adds the key that the server needs to the context."
  def start!(context) do
    directory = Path.join(context.artifacts, "git")
    File.mkdir_p!(directory)

    File.write!(Path.join(directory, "Dockerfile"), """
    FROM #{System.get_env("EXDOCK_TEST_BASE_IMAGE", "alpine:3.24")}
    RUN apk add --no-cache age busybox-extras git git-daemon sops && mkdir -p /www/cgi-bin /work
    RUN printf '#!/bin/sh\\nexport GIT_PROJECT_ROOT=/srv GIT_HTTP_EXPORT_ALL=1\\nexec git http-backend\\n' > /www/cgi-bin/git && \\
      chmod +x /www/cgi-bin/git && printf '/cgi-bin:oauth2:#{@token}\\n' > /etc/httpd.conf && \\
      git config --system safe.directory '*' && git config --system user.name Test && \\
      git config --system user.email test@example.com && age-keygen -o /age.key
    CMD ["httpd", "-f", "-p", "80", "-h", "/www", "-c", "/etc/httpd.conf"]
    """)

    H.setup_command!(context, ["build", "-t", "fixture:git", directory], 300)
    H.docker!(context, ["run", "-d", "--name", @container, "--network", "suite-net", "fixture:git"])
    Map.put(context, :age_key, shell!(context, "grep AGE-SECRET-KEY /age.key"))
  end

  def url(repository), do: "http://#{@container}/cgi-bin/git/#{repository}.git"
  def token, do: @token

  @doc """
  Replaces the whole content of a repository and pushes it.

    * `:encrypt` lists files that SOPS encrypts first
    * `:run` is a shell command that runs in the work tree before the commit
  """
  def commit!(context, repository, files, opts \\ []) do
    local = Path.join(context.artifacts, "work-#{System.unique_integer([:positive])}")

    for {path, content} <- files do
      target = Path.join(local, path)
      File.mkdir_p!(Path.dirname(target))
      File.write!(target, content)
    end

    File.mkdir_p!(local)
    work = "/work/#{repository}"

    shell!(context, """
    if [ ! -d #{work} ]; then
      git init -q --bare /srv/#{repository}.git
      git init -q -b main #{work}
    fi
    find #{work} -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +
    """)

    H.docker!(context, ["cp", local <> "/.", "#{@container}:#{work}"])
    File.rm_rf!(local)

    encrypt =
      for path <- Keyword.get(opts, :encrypt, []), do: "sops encrypt --age \"$(age-keygen -y /age.key)\" --in-place #{path}\n"

    shell!(context, """
    cd #{work}
    #{encrypt}#{Keyword.get(opts, :run, "")}
    git add --all
    git commit -q --allow-empty -m change
    git push -q /srv/#{repository}.git main
    """)
  end

  def shell!(context, script), do: H.docker!(context, ["exec", @container, "sh", "-euc", script])
end
