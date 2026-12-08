// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.34;

import {Test} from "forge-std/Test.sol";
import {Dework} from "../src/Dework.sol";
import {FreelancerProfile, CreateJobListingInput, JobListing} from "../src/types/DeworkTypes.sol";

contract DeworkTest is Test {
    Dework public dework;
    address initialOwner = makeAddr("owner");

    error Dework_UnauthourizedEmployer(uint256 employerId, address caller);
    error Dework_IncorrectJobCreationFee(uint256 expectedFee, uint256 actualFee);
    error Dework_InvalidJobId(uint256 employerId, uint256 jobId);
    error Dework_UnauthourizedFreelancer(uint256 freelancerId, address caller);
    error Dework_JobClosed(uint256 jobId);

    function setUp() public {
        dework = new Dework(initialOwner);
    }

    function testOwnerIsInitialized() public view {
        address contractOwner = dework.owner();
        assertEq(initialOwner, contractOwner);
    }

    // Freelancer Registration
    function testRegisterFreelancerProfile() public {
        string memory name = "Kshitij";
        uint8 experienceYears = 20;
        uint256 hourlyRateWei = 100;
        uint256 freelancerId = dework.getNumberOfRegisteredFreelancers();
        address freelancerAddr = makeAddr("freelancerAddr");

        vm.prank(freelancerAddr);
        dework.registerFreelancerProfile(name, experienceYears, hourlyRateWei);

        FreelancerProfile memory freelancer = dework.getFreelancerProfile(freelancerId);

        assertEq(freelancer.id, freelancerId);
        assertEq(freelancer.name, name);
        assertEq(freelancer.hourlyRateWei, hourlyRateWei);
        assertEq(freelancer.experienceYears, experienceYears);
        assertEq(freelancer.isAvailableHire, true);
        assertEq(freelancer.wallet, freelancerAddr);

        assertEq(dework.freelancerIdToAddress(freelancerId), freelancerAddr);

        assertEq(dework.getNumberOfRegisteredFreelancers(), 1);
    }

    // Employer Registration
    function testRegisterEmployerProfile() public {
        address employer = makeAddr("employer");
        string memory employerName = "Raju";

        uint256 employerId = dework.getNumberOfRegisteredEmployers();

        vm.prank(employer);
        dework.registerEmployerProfile(employerName);

        assertEq(dework.getNumberOfRegisteredEmployers(), 1);

        assertEq(dework.employerIdToAddress(employerId), employer);

        (uint256 storedId, string memory storedName, address storedWallet, bool isHiring) =
            dework.employerProfiles(employerId);

        assertEq(storedId, employerId);
        assertEq(storedName, employerName);
        assertEq(storedWallet, employer);
        assertEq(isHiring, false);
    }

    // Create Job Listing
    function testCreateJobListingRevertsWhenEmployerIsNotRegistered() public {
        address employer = makeAddr("employer");
        uint256 unRegisteredEmployerId = 100;

        CreateJobListingInput memory jobListing = CreateJobListingInput({
            title: "Solidity Developer", description: "Skilled Worker", deadlineTimestamp: 100, fixedPriceInWei: 10
        });

        vm.prank(employer);
        vm.expectRevert(abi.encodeWithSelector(Dework_UnauthourizedEmployer.selector, unRegisteredEmployerId, employer));

        dework.createJobListing(unRegisteredEmployerId, jobListing);
    }

    function testCreateJobListingWhenEmployerIsRegistered() public {
        address employer = makeAddr("employer");
        vm.deal(employer, 1 ether);

        vm.startPrank(employer);

        dework.registerEmployerProfile("Raju");

        uint256 employerId = 0;

        CreateJobListingInput memory jobListing = CreateJobListingInput({
            title: "Solidity Developer", description: "Skilled Worker", deadlineTimestamp: 100, fixedPriceInWei: 10
        });

        uint256 contractBeforeBalance = address(dework).balance;
        uint256 expectedDeadline = block.timestamp + 100;

        dework.createJobListing{value: 10}(employerId, jobListing);

        vm.stopPrank();

        uint256 contractAfterBalance = address(dework).balance;

        JobListing[] memory jobList = dework.getJobList(employerId);

        // Check contract balance
        assertEq(contractAfterBalance - contractBeforeBalance, 10);

        // Check all job listing fields
        assertEq(jobList.length, 1);
        assertEq(jobList[0].id, 0);
        assertEq(jobList[0].title, "Solidity Developer");
        assertEq(jobList[0].description, "Skilled Worker");
        assertEq(jobList[0].deadlineTimestamp, expectedDeadline);
        assertEq(jobList[0].isOpen, true);
        assertEq(jobList[0].fixedPriceInWei, 10);
        assertEq(jobList[0].hiredFreelancerId, 0);
        assertEq(jobList[0].hasHiredFreelancer, false);
        assertEq(jobList[0].isPaid, false);

        // Check employer escrow balance
        assertEq(dework.employerBalance(employerId), 10);
    }

    function testCreateJobListingRevertsWhenEmployerSendWrongJobCreationFee() public {
        address employer = makeAddr("employer");
        vm.deal(employer, 1 ether);

        vm.prank(employer);
        dework.registerEmployerProfile("Raju");

        uint256 employerId = 0;

        CreateJobListingInput memory jobListing = CreateJobListingInput({
            title: "Solidity Developer", description: "Skilled Worker", deadlineTimestamp: 100, fixedPriceInWei: 10
        });

        vm.expectRevert(abi.encodeWithSelector(Dework_IncorrectJobCreationFee.selector, 10, 9));

        vm.prank(employer);
        dework.createJobListing{value: 9}(employerId, jobListing);

        assertEq(dework.getNumberOfCreatedJobList(employerId), 0);
        assertEq(dework.employerBalance(employerId), 0);
    }

    // Hire Freelancer - Happy Path
    function testHireFreelancer() public {
        address employer = makeAddr("employer");
        address freelancer = makeAddr("freelancer");

        vm.deal(employer, 1 ether);

        // Register employer
        vm.prank(employer);
        dework.registerEmployerProfile("Raju");

        // Register freelancer
        vm.prank(freelancer);
        dework.registerFreelancerProfile("Kshitij", 5, 100);

        uint256 employerId = 0;
        uint256 freelancerId = 0;

        // Create job listing
        CreateJobListingInput memory jobListing = CreateJobListingInput({
            title: "Solidity Developer",
            description: "Smart Contract Developer",
            deadlineTimestamp: 100,
            fixedPriceInWei: 10
        });

        vm.prank(employer);
        dework.createJobListing{value: 10}(employerId, jobListing);

        uint256 jobId = 0;

        // Hire freelancer
        vm.prank(employer);
        dework.hireFreelancer(employerId, freelancerId, jobId);

        // Verify job details
        JobListing[] memory jobList = dework.getJobList(employerId);

        assertEq(jobList[0].hiredFreelancerId, freelancerId);
        assertEq(jobList[0].hasHiredFreelancer, true);
        assertEq(jobList[0].isOpen, false);

        // Job should not be paid immediately
        assertEq(jobList[0].isPaid, false);
    }

    // Hire Freelancer - Sad Paths
    function testHireFreelancerRevertsWhenEmployerIsNotRegistered() public {
        address employer = makeAddr("employer");
        uint256 employerId = 0;

        vm.expectRevert(abi.encodeWithSelector(Dework_UnauthourizedEmployer.selector, employerId, employer));

        vm.prank(employer);
        dework.hireFreelancer(employerId, 0, 0);
    }

    function testHireFreelancerRevertsWhenJobIdIsInvalid() public {
        address employer = makeAddr("employer");
        address freelancer = makeAddr("freelancer");

        vm.deal(employer, 1 ether);

        vm.prank(employer);
        dework.registerEmployerProfile("Raju");

        vm.prank(freelancer);
        dework.registerFreelancerProfile("Kshitij", 5, 100);

        uint256 employerId = 0;
        uint256 freelancerId = 0;
        uint256 invalidJobId = 0;

        vm.expectRevert(abi.encodeWithSelector(Dework_InvalidJobId.selector, employerId, invalidJobId));

        vm.prank(employer);
        dework.hireFreelancer(employerId, freelancerId, invalidJobId);
    }

    function testHireFreelancerRevertsWhenFreelancerIsNotRegistered() public {
        address employer = makeAddr("employer");
        vm.deal(employer, 1 ether);

        vm.prank(employer);
        dework.registerEmployerProfile("Raju");

        uint256 employerId = 0;

        CreateJobListingInput memory jobListing = CreateJobListingInput({
            title: "Solidity Developer",
            description: "Smart Contract Developer",
            deadlineTimestamp: 100,
            fixedPriceInWei: 10
        });

        vm.prank(employer);
        dework.createJobListing{value: 10}(employerId, jobListing);

        uint256 invalidFreelancerId = 0;

        vm.expectRevert(abi.encodeWithSelector(Dework_UnauthourizedFreelancer.selector, invalidFreelancerId, employer));

        vm.prank(employer);
        dework.hireFreelancer(employerId, invalidFreelancerId, 0);
    }

    function testHireFreelancerRevertsWhenJobIsAlreadyClosed() public {
        address employer = makeAddr("employer");
        address freelancer = makeAddr("freelancer");

        vm.deal(employer, 1 ether);

        vm.prank(employer);
        dework.registerEmployerProfile("Raju");

        vm.prank(freelancer);
        dework.registerFreelancerProfile("Kshitij", 5, 100);

        uint256 employerId = 0;
        uint256 freelancerId = 0;

        CreateJobListingInput memory jobListing = CreateJobListingInput({
            title: "Solidity Developer",
            description: "Smart Contract Developer",
            deadlineTimestamp: 100,
            fixedPriceInWei: 10
        });

        vm.prank(employer);
        dework.createJobListing{value: 10}(employerId, jobListing);

        uint256 jobId = 0;

        // First hiring should succeed
        vm.prank(employer);
        dework.hireFreelancer(employerId, freelancerId, jobId);

        // Second hiring should revert because job is closed
        vm.expectRevert(abi.encodeWithSelector(Dework_JobClosed.selector, jobId));

        vm.prank(employer);
        dework.hireFreelancer(employerId, freelancerId, jobId);
    }
}
