using Microsoft.Extensions.DependencyInjection;
using Microsoft.VisualStudio.TestTools.UnitTesting;
using Remotely.Server.Services;
using Remotely.Shared.Dtos;
using Remotely.Shared.Models;
using System.Threading.Tasks;

namespace Remotely.Server.Tests;

[TestClass]
[DoNotParallelize]
public class DeviceAuthenticationTests
{
    private static readonly string _secret = new('A', 64);
    private static readonly string _otherSecret = new('B', 64);
    private IDataService _dataService = null!;
    private TestData _testData = null!;

    [TestInitialize]
    public async Task TestInit()
    {
        _testData = new TestData();
        await _testData.Init();
        _dataService = IoCActivator.ServiceProvider.GetRequiredService<IDataService>();
    }

    [TestCleanup]
    public void TestCleanup() => _testData.ClearData();

    [TestMethod]
    public async Task NewDevice_EnrollsAndReconnects()
    {
        var first = await _dataService.AuthenticateDevice(NewDevice(), _secret);
        Assert.IsTrue(first.IsSuccess);
        Assert.IsNotNull(first.Value!.SecretHash);
        Assert.AreNotEqual(_secret, first.Value.SecretHash);

        var second = await _dataService.AuthenticateDevice(NewDevice(), _secret);
        Assert.IsTrue(second.IsSuccess);
    }

    [TestMethod]
    public async Task EnrolledDevice_WrongSecret_IsRefusedAndUnchanged()
    {
        await _dataService.AuthenticateDevice(NewDevice(), _secret);

        var impostor = NewDevice();
        impostor.DeviceName = "Impostor";
        var result = await _dataService.AuthenticateDevice(impostor, _otherSecret);

        Assert.IsFalse(result.IsSuccess);
        var saved = await _dataService.GetDevice(_testData.Org1Id, "NewDevice");
        Assert.AreEqual("NewDeviceName", saved.Value!.DeviceName);
    }

    [TestMethod]
    [DataRow("")]
    [DataRow("too-short")]
    [DataRow("ZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZ")]
    public async Task MalformedSecret_IsRefused(string secret)
    {
        var result = await _dataService.AuthenticateDevice(NewDevice(), secret);
        Assert.IsFalse(result.IsSuccess);
    }

    [TestMethod]
    public async Task EnrollmentTurnedOff_RefusesNewButKeepsEnrolled()
    {
        await _dataService.AuthenticateDevice(NewDevice(), _secret);

        var settings = await _dataService.GetSettings();
        settings.AllowNewDevices = false;
        await _dataService.SaveSettings(settings);

        var unknown = NewDevice();
        unknown.ID = "AnotherDevice";
        Assert.IsFalse((await _dataService.AuthenticateDevice(unknown, _otherSecret)).IsSuccess);
        Assert.IsTrue((await _dataService.AuthenticateDevice(NewDevice(), _secret)).IsSuccess);
    }

    [TestMethod]
    public async Task UnclaimedRecord_CannotBeClaimedFromAnotherOrganization()
    {
        await _dataService.CreateDevice(new DeviceSetupOptions()
        {
            DeviceID = "NewDevice",
            OrganizationID = _testData.Org1Id
        });

        var outsider = NewDevice();
        outsider.OrganizationID = _testData.Org2Id;
        Assert.IsFalse((await _dataService.AuthenticateDevice(outsider, _otherSecret)).IsSuccess);
        Assert.IsTrue((await _dataService.AuthenticateDevice(NewDevice(), _secret)).IsSuccess);
    }

    private DeviceClientDto NewDevice() => new()
    {
        ID = "NewDevice",
        DeviceName = "NewDeviceName",
        OrganizationID = _testData.Org1Id
    };
}
