# Package Development

For the current end-to-end process, see the [package development guide](../../packages/package-development/index.md).
Packages consume unmodified upstream charts as dependencies and use `bb-common`
as a regular subchart for shared security and networking resources, following
[ADR 12](../adrs/0012-standard-package-architecture.md) and
[ADR 14](../adrs/0014-consume-bb-common-as-a-helm-subchart.md).

Package is the term we use for an application that has been prepared to be deployed with the Big Bang helm chart. Big Bang Packages are wrappers around Helm charts. All of the pertinent information should be included in the chart/values.yaml for configuration of the Package. These values are then available to be overridden in the Big Bang chart/values.yaml file. The goal of these Packages is to take something that might be very complex and simplify it for consumers of Big Bang. Rational and safe defaults should be used where possible while also allowing for overriding values when fine-grained control is needed. As much as possible, test after each step so that the errors don't pile up; "code a little, test a little." The steps are provided in the following:

1. Create a repository under the appropriate group (e.g., Security Tools, Developer Tools, Collaboration Tools) in [Repo1](https://repo1.dso.mil/big-bang/apps).

2. Create a "main" branch that will serve as the master branch.

3. There are two ways to start a new package.  

    a. If there is no upstream helm chart, we create a helm chart from scratch. Here is a T3 video that demonstrates creating a new helm chart. Create a directory called "chart" in your repo, change to the chart directory, and scaffold a new chart in the chart directory.

        ```shell
        # Scaffold new helm chart
        mkdir chart
        cd chart
        helm create name-of-your-application
        ```

    b. If there is an existing upstream chart, create a passthrough wrapper chart
    with the unmodified upstream chart as a dependency, normally aliased as
    `upstream`. Put Big Bang-required upstream overrides under `upstream` in
    `chart/values.yaml`. See [Upstream Integration](package-integration/upstream.md#helm-chart)
    for the `Chart.yaml` example.

    Add `bb-common` as a regular subchart and configure its values under
    `bb-common`; do not add thin templates calling its legacy render interfaces.
    See [bb-common Subchart Integration](package-integration/bb-common.md).

4. Run a helm dependency update that will download any external sub-chart dependencies. Commit any *.tgz files that are downloaded into the "charts" directory. The reason for doing this is that BigBang Packages must be able to be installed in an air-gap without any internet connectivity.

    ```shell
    helm dependency update ./chart
    ```

5. Edit the Chart.yaml and set the chart ```version:``` number to be compliant with the charter versioning which is {UpstreamChartVersion}-bb.{BigBangVersion}. Note that the chart version is not the same thing as the application version. If this is a patch to an existing Package chart then increment the {BigBangVersion}. Here is an example from Gitlab Runner.

    ```yaml
    apiVersion: v2
    name: gitlab-runner
    version: 0.19.2-bb.3
    appVersion: 13.2.2
    description: GitLab Runner
    ```

6. In `chart/values.yaml`, override upstream images with compatible Iron Bank images under the upstream chart's values scope, normally `upstream`. See the [image override example](../../packages/package-development/index.md) in the package development guide. Here is a command to identify the images that need to be changed.

    ```shell
    # list images
    helm template <releasename> ./chart -n <namespace> -f chart/values.yaml | grep image:
    ```

    Configure the upstream chart's image pull secret reference to use `private-registry`.

7. Configure application ingress through `bb-common.routes.inbound`. The
subchart renders the VirtualService and related resources; see
[Service Mesh Integration](package-integration/bb-common.md#2-service-mesh-integration).

8. Configure required traffic through `bb-common.networkPolicies`, including
the service-account identities needed for generated authorization policies.
See [Network Policies](package-integration/bb-common.md#3-network-policies) and
[Authorization Policies](package-integration/bb-common.md#4-authorization-policies).
Keep package-specific templates only for requirements these values cannot express.

9. Add a Continuous Integration (CI) pipeline to the Package. A Package should be able to be deployed by itself, independently from the Big Bang chart. The Package pipeline takes advantage of this to run a Package pipeline test. The package testing is done with a helm test library. Reference the [pipeline documentation](https://repo1.dso.mil/big-bang/pipeline-templates/pipeline-templates#using-the-infrastructure-in-your-package-ci-gitlab-pipeline) for how to create a pipeline and also [detailed instructions](https://repo1.dso.mil/big-bang/apps/library-charts/gluon/-/blob/master/docs/bb-tests.md) in the gluon library. Instructions are not repeated here.

10. Documentation for the Package should be included. A "docs" directory would include all detailed documentation. Reference other Packages for examples.

    a. You should include a `DEVELOPMENT_MAINTENANCE.md` file in this directory. Outlined in this file should the following: 
    
    * How to update the package.
    * How to deploy the package in a test environment.
    * How to test the package.
    * A list of modifications that were made from the upstream chart.


11. Add the following markdown files to complete the Package. Reference other that Packages for examples of how to create them.

    ```shell
    CHANGELOG.md      <  standard history of changes made  
    CODEOWNERS        <  list of the code maintainers. Minimum of two people from separate organizations  
    CONTRIBUTING.md   <  instructions for how to contribute to the project  
    README.md         <  introduction and high level information  
    ```

12. Create a top-level tests directory and inside put a test-values.yaml file that includes any special values overrides that are needed for CI pipeline testing. Refer to other packages for examples. But this is specific to what is needed for your package.

    ```shell
    mkdir tests
    touch test-values.yaml
    ```

13. At a high level, a Package structure should look like this (below) when you are finished.  

    ```plaintext
    ├── chart/
        ├── Chart.yaml
        ├── Chart.lock
        ├── values.yaml
        ├── charts/
          ├── bb-common-*.tgz
          └── upstream-chart-*.tgz
        ├── templates/
          └── bigbang/
              └── package-specific-resources.yaml
        ├── tests/
          ├── cypress/
          └── scripts/
    ├── docs/
        ├── DEVELOPMENT_MAINTENANCE.md
        ├── documentation-file-1.md
        └── documentation-file-2.md
    ├── tests/
        └── test-values.yaml
    ├── CHANGELOG.md
    ├── CODEOWNERS
    ├── CONTRIBUTING.md
    └── README.md
    ```

14. Merging code should require approval from a minimum of two codeowners. To se tup merge requests to work properly with CODEOWNERS approval, change these settings in your project:  

     a. Under Settings → General → Merge Request Approvals, change "Any eligible user" "Approvals required" to 1. Also ensure that "Require new approvals when new commits are added to an MR" is checked.  

     b. Under Settings → Repository → Protected Branches, add the main branch with "Developers + Maintainers" allowed to merge, "No one" allowed to push, and "Codeowner approval required" turned on.  

     c. Under Settings → Repository → Default Branch, ensure that main is selected.  

15. Development Testing Cycle: Test your Package chart by deploying with helm. Test frequently so you don't pile up multiple layers of errors. The goal is for Packages to be deployable independently of the bigbang chart. Most upstream helm charts come with internal services like a database that can be toggled on or off. If available use them for testing and CI pipelines. In some cases this is not an option. You can manually deploy required in-cluster services in order to complete your development testing.  Here is an example of an in-cluster postgres database.

    ```shell
    helm repo add bitnami https://charts.bitnami.com/bitnami
    helm install postgres bitnami/postgresql -n postgres --create-namespace --set postgresqlPostgresPassword=postgres --set postgresqlPassword=postgres
    # test it
    kubectl run postgresql-postgresql-client --rm --tty -i --restart='Never' --namespace default --image bitnami/postgresql --env="PGPASSWORD=postgres" --command -- psql --host postgres-postgresql-headless.postgres.svc.cluster.local -U postgres -d postgres -p 5432
    # Postgres commands
    \l             < list tables
    \du            < list users
    \q             < quit
    ```

    Here is an example of an in-cluster object storage service using MinIO (api compatible with AWS S3 storage)

    ```shell
    helm repo add minio https://helm.min.io/
    helm install minio minio/minio --set accessKey=myaccesskey --set secretKey=mysecretkey -n minio --create-namespace
    # test and configure it
    kubectl run minio-mc-client --rm --tty -i --restart='Never' --namespace default --image minio/mc --command -- bash
    # MinIo commands
    mc alias set minio http://minio.minio.svc.cluster.local:9000 myaccesskey mysecretkey      < set a connection alias
    mc mb minio/myBucket          < make a bucket
    mc ls minio                   < list the buckets
    ```

    Create a local directory on your workstation where you store your helm values override files. Don't make test changes in the Package values.yaml because they could accidentally be committed. The most convenient location is in a sibling directory next to the Package repo. Here is an example directory structure:

    ```plaintext
    ├── PackageRepo/
    └── overrides/
          └── override-values.yaml
    ```

    Here are the dev test steps you can iterate:

    ```shell
    # Test that the helm chart templates successfully and examine the output to insure expected results
    helm template <releasename> ./chart -n <namespace> -f ../overrides/override-values.yaml
    # Deploy with helm
    helm upgrade -i <releasename> ./chart -n <namespace> --create-namespace -f ../overrides/override-values.yaml
    # Conduct testing
    # Tear down
    helm delete <releasename> -n <namespace>
    # Manually delete the namespace to insure that everything is gone
    kubectl delete ns <namespace>
    ```

16. Wait to create a git tag release until integration testing with BigBang chart is completed.  You will very likely discover more Package changes that are needed during BigBang integration. When you are confident that the Package code is complete, squash commits and rebase your development branch with the "main" branch.

    ```shell
    git rebase origin/main
    git reset $(git merge-base origin/main $(git rev-parse --abbrev-ref HEAD))
    git add -A
    git commit -m "feat: example conventional commit"
    git push --force
    ```

17. Then, create a merge request to branch "main."

18. After the merge create a git tag following the charter convention of {UpstreamChartVersion}-bb.{BigBangVersion}. The tag should exactly match the chart version in the Chart.yaml.
example:    1.2.3-bb.0

## Private registry secret creation

In some instances you may wish to manually create a private-registry secret in the namespace or during a helm deployment.  There are a couple of ways to do this:

19. The first way is to add the secret manually using kubectl. This method is useful for standalone package testing/development.

    ```shell
    kubectl create secret docker-registry private-registry --docker-server="https://registry1.dso.mil" --docker-username='Username' --docker-password="CLI secret" --docker-email=<your-email> --namespace=<package-namespace>
    ```

20. The second is to create a yaml file containing the secret and apply it during a helm install. This method is applicable when installing your new package as part of the Big Bang chart. In this example the file name is "reg-creds.yaml":

    Create the file with the secret contents:

    ```yaml
    registryCredentials:
    registry: registry1.dso.mil
    username: ""
    password: ""
    email: ""
    ```

    Then include a reference to your file during your helm install command by adding the below `-f` to your Big Bang install command:

    ```shell
    -f reg-creds.yaml
    ```

21. Integrate the package using the [Package Lifecycle Integration Documents](package-lifecycle/integration.md).
