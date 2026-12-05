{-# LANGUAGE OverloadedStrings #-}

{- | Every provider effect this project performs, as a described command.

§ KK admits one closed effect vocabulary and one interpreter for it, and this
module is where a host provider's operations enter that vocabulary. Each
function returns a 'HostCommand' value for a closed provider host tool: the
exact argument vector, the stdio disposition, and the frame whose process reads
it. None of them can run anything, which is the property that makes an argument
vector comparable by application rather than only observable by launching it.

The pairing with "HostBootstrap.Substrate.Provider.Report" is the whole design.
This module says what to ask; that one says what an answer means. A driver
composes the two and holds its clauses through the seam
("HostBootstrap.Ownership.Primitive"), so no step of a provider transaction is
a program written in another language and parsed back.

__Objective boundary.__ Every command here is interpreted by a process of the
__outer host__ — the provider's own client, run where the binary is running. A
command whose argument vector /crosses into/ the instance is not rendered here:
§ LL admits one crossing renderer and it is the lift's own fold, which the
[ensure-reconcilers phase](../../../../../../DEVELOPMENT_PLAN/phase-8-ensure-reconcilers.md)
owns. Adding a second one here would be exactly the duplication the rule exists
to prevent.

The destructive delete is likewise not written here. It goes through the frame
table's one guarded delete ("HostBootstrap.Substrate.Frame"), which admits a
name only when it carries the project's guard prefix; this module supplies the
argument vector for a name already admitted, so it cannot render a removal the
guard would have refused.
-}
module HostBootstrap.Substrate.Provider.Command (
    -- * What an instance is declared as
    ProviderSizing (..),

    -- * The configuration keys a clause is held through
    providerOwnerConfigKey,
    providerIdentityConfigKey,

    -- * Observing
    listInstanceCommand,
    readInstanceConfigCommand,
    listShareDevicesCommand,
    readShareDeviceCommand,

    -- * Mutating
    launchInstanceCommand,
    startInstanceCommand,
    stopInstanceCommand,
    restartInstanceCommand,
    deleteInstanceCommand,
    attachShareDeviceCommand,

    -- * Guest-VM creation and observation
    limaOwnerEnvironmentKey,
    listLimaInstanceCommand,
    createLimaInstanceCommand,
    startLimaInstanceCommand,
    installWslInstanceCommand,
    listRunningWslCommand,
)
where

import Data.Aeson ((.=))
import qualified Data.Aeson as Aeson
import qualified Data.ByteString.Lazy as LazyBytes
import qualified Data.Text as Text
import qualified Data.Text.Encoding as TextEncoding
import Data.Word (Word64)
import HostBootstrap.Effect.Vocabulary (HostCommand, hostCommand, withCommandStdin)
import HostBootstrap.HostTool (HostTool (Incus, Lima, Wsl))
import HostBootstrap.Ownership.Object (OwnerClaim, ownerClaimText)
import HostBootstrap.Substrate.Frame (FrameNoun (IncusInstance), guardedDeleteArgs)

-- ---------------------------------------------------------------------------
-- What an instance is declared as

{- | The declared size of one provider instance.

Rendered once, here, from the quantities the plan already carries. Written at
each call site instead, the same three numbers would reach the provider under
three spellings, and only one of them would be the one a readback compares
against.
-}
data ProviderSizing = ProviderSizing
    { sizingCpu :: Word64
    , sizingMemory :: String
    , sizingStorage :: String
    }
    deriving (Eq, Show)

-- ---------------------------------------------------------------------------
-- The configuration keys

{- | The key carrying this run's own owner tag.

Written into the instance by the launch itself, so the tag exists from the
moment the instance does. That is what closes the window between clause 2's
durable record and clause 3's identity binding: a launch that succeeded and then
lost its answer leaves an instance that names the record that created it.
-}
providerOwnerConfigKey :: String
providerOwnerConfigKey = "user.hostbootstrap.owner"

{- | The key carrying the instance's stable identity.

The provider's own, not this project's: clause 3 binds what the owning authority
knows about the object, exactly as the kernel face binds @device:inode@.
-}
providerIdentityConfigKey :: String
providerIdentityConfigKey = "volatile.uuid"

-- ---------------------------------------------------------------------------
-- Observing

{- | Ask the provider which instances it names, and in which lifecycle state.

Both columns in one question, because a presence answered by one command and a
state answered by another are two answers that can disagree about the moment
they describe.
-}
listInstanceCommand :: String -> HostCommand
listInstanceCommand instanceName =
    hostCommand Incus ["list", instanceName, "--format", "csv", "-c", "ns"]

-- | Ask the provider for one configuration value of one instance.
readInstanceConfigCommand :: String -> String -> HostCommand
readInstanceConfigCommand instanceName key =
    hostCommand Incus ["config", "get", instanceName, key]

-- | Ask the provider which devices an instance carries.
listShareDevicesCommand :: String -> HostCommand
listShareDevicesCommand instanceName =
    hostCommand Incus ["config", "device", "list", instanceName]

-- | Ask the provider for one property of one device an instance carries.
readShareDeviceCommand :: String -> String -> String -> HostCommand
readShareDeviceCommand instanceName device key =
    hostCommand Incus ["config", "device", "get", instanceName, device, key]

-- ---------------------------------------------------------------------------
-- Mutating

{- | Create the instance, sized as declared and tagged with this run's owner.

The owner tag rides on the creating command rather than on a configuration write
that follows it, so there is no interval in which the instance exists without
naming the record that owns it.
-}
launchInstanceCommand ::
    -- | the instance's own name
    String ->
    -- | the image it is created from
    String ->
    ProviderSizing ->
    -- | this run's owner tag, from its durable origin record
    String ->
    HostCommand
launchInstanceCommand instanceName image sizing ownerTag =
    hostCommand
        Incus
        [ "--quiet"
        , "launch"
        , image
        , instanceName
        , "--vm"
        , "-c"
        , "limits.cpu=" <> show (sizingCpu sizing)
        , "-c"
        , "limits.memory=" <> sizingMemory sizing
        , "-c"
        , providerOwnerConfigKey <> "=" <> ownerTag
        , "-d"
        , "root,size=" <> sizingStorage sizing
        ]

-- | Start an instance the provider already names.
startInstanceCommand :: String -> HostCommand
startInstanceCommand instanceName = hostCommand Incus ["start", instanceName]

{- | Stop an instance the provider already names.

The @--force@ action powers the VM off without a clean guest shutdown, so
unflushed guest writes can be lost. It carries no name guard: the calling
ownership transaction re-observes the exact owned instance before and after
the stop. The forced action does not wait on an unresponsive guest agent.
-}
stopInstanceCommand :: String -> HostCommand
stopInstanceCommand instanceName = hostCommand Incus ["stop", instanceName, "--force"]

{- | Restart an owned running instance after attaching a disk device.

Incus records a disk device on a running VM before its @virtiofs@ mount is
necessarily visible in the guest.  The share transaction therefore makes the
provider cross the one boot boundary that activates the declared device before
the share can be bound and published.

The @--force@ restart powers the VM off without a clean guest shutdown and can
lose unflushed guest writes. Its calling share transaction re-observes the
exact owned instance around this name-addressed action.
-}
restartInstanceCommand :: String -> HostCommand
restartInstanceCommand instanceName = hostCommand Incus ["restart", instanceName, "--force"]

{- | Remove an instance, through the frame table's one guarded delete.

The guard prefix is the project's own namespace and the refusal reads in the
provider's own noun, both from the table. This module contributes only the
argument vector for a name the guard has admitted, so an instance outside the
namespace — and the two degenerate inputs that make the guard vacuous — have no
command at all rather than a command that is not run.
-}
deleteInstanceCommand ::
    -- | the project's guard prefix
    String ->
    -- | the instance to remove
    String ->
    Either String HostCommand
deleteInstanceCommand prefix instanceName =
    fmap
        (hostCommand Incus)
        ( guardedDeleteArgs
            IncusInstance
            prefix
            instanceName
            (\admitted -> ["delete", admitted, "--force"])
        )

{- | Attach one host directory to an instance as a disk device.

The device name is the caller's, derived from the share's own binding, so the
same prepared share always addresses the same device and a different binding
never addresses it.
-}
attachShareDeviceCommand ::
    -- | the instance
    String ->
    -- | the device name
    String ->
    -- | the host path
    String ->
    -- | the guest path
    String ->
    HostCommand
attachShareDeviceCommand instanceName device source target =
    hostCommand
        Incus
        [ "config"
        , "device"
        , "add"
        , instanceName
        , device
        , "disk"
        , "source=" <> source
        , "path=" <> target
        ]

-- | Ordinary creation metadata, present before a Lima instance can be started.
limaOwnerEnvironmentKey :: String
limaOwnerEnvironmentKey = "HOSTBOOTSTRAP_OWNER"

-- | JSON preserves the exact directory and claim, beside the instance state.
listLimaInstanceCommand :: String -> HostCommand
listLimaInstanceCommand name =
    hostCommand Lima (limaQuietArguments <> ["list", "--format", "json", name])

{- | Create only, carrying the record's claim as structured configuration.

The image base contributes no default host-home mount. The one declared mount
therefore has exactly the supplied source, target and write policy. This is
data on stdin, with no provisioning script, shell or template program.
-}
createLimaInstanceCommand :: String -> ProviderSizing -> FilePath -> FilePath -> OwnerClaim -> HostCommand
createLimaInstanceCommand name sizing source target claim =
    withCommandStdin (Text.unpack (TextEncoding.decodeUtf8 (LazyBytes.toStrict (Aeson.encode configuration)))) $
        hostCommand Lima (limaQuietArguments <> ["create", "--name", name, "-"])
  where
    configuration =
        Aeson.object
            [ "base" .= (["template:_images/ubuntu-24.04"] :: [String])
            , "vmType" .= ("vz" :: String)
            , "cpus" .= sizingCpu sizing
            , "memory" .= sizingMemory sizing
            , "disk" .= sizingStorage sizing
            , "containerd" .= Aeson.object ["system" .= False, "user" .= False]
            , "mounts" .= [Aeson.object ["location" .= source, "mountPoint" .= target, "writable" .= True]]
            , "env" .= Aeson.object ["HOSTBOOTSTRAP_OWNER" .= ownerClaimText claim]
            ]

-- | Start without editing the existing instance's configuration or claim.
startLimaInstanceCommand :: String -> HostCommand
startLimaInstanceCommand name =
    hostCommand Lima (limaQuietArguments <> ["start", "--timeout", "15m", name])

limaQuietArguments :: [String]
limaQuietArguments = ["--log-level=error", "--tty=false"]

-- | Install under the recorded owned namespace, without launching the guest.
installWslInstanceCommand :: String -> FilePath -> String -> HostCommand
installWslInstanceCommand name location disk =
    hostCommand
        Wsl
        [ "--install"
        , "-d"
        , "Ubuntu-24.04"
        , "--name"
        , name
        , "--location"
        , location
        , "--no-launch"
        , "--vhd-size"
        , disk
        ]

-- | List running distributions only. Listing never launches a distribution.
listRunningWslCommand :: HostCommand
listRunningWslCommand = hostCommand Wsl ["--list", "--running", "--quiet"]
